"""Turns what the user types into speech the other person hears.

This is the half of CallCentral that matters most to someone who cannot speak
on a call. They type a sentence; the far end hears it in a natural voice, in
the flow of the conversation.

OpenAI returns 24 kHz PCM; the call runs at 8 kHz, so the audio is downsampled
and cut into the 20 ms frames AudioSocket expects.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import urllib.request
import time
import uuid
import wave
from typing import List, Optional

from . import protocol, resample

log = logging.getLogger("audio_worker.tts")

SPEECH_URL = "https://api.openai.com/v1/audio/speech"
DEFAULT_MODEL = "gpt-4o-mini-tts"

# Mapped from the app's voice choice (scope 2). "Neutral" is the safe default
# for anyone who has not picked one.
VOICES = {
    "warmFemale": "shimmer",
    "warmMale": "onyx",
    "neutral": "alloy",
}
DEFAULT_VOICE = "alloy"


class Speech:
    """Synthesises speech and hands it back as call-ready audio frames."""

    def __init__(
        self,
        api_key: Optional[str] = None,
        model: str = DEFAULT_MODEL,
    ) -> None:
        self._api_key = api_key or os.environ.get("OPENAI_API_KEY", "")
        self._model = model

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    async def wav_for(self, text: str, voice=None, directory="/tmp/callcentral"):
        """Renders [text] to an 8 kHz WAV and returns its path without the
        extension, which is the form Asterisk playback expects.

        Playing a file into the call's bridge is how typed speech reaches the
        other person. Writing into the tap instead does nothing: the tap is a
        passive copy of the call, not part of it.
        """
        if not (self.configured and text.strip()):
            return None
        try:
            pcm24 = await asyncio.get_event_loop().run_in_executor(
                None, lambda: self._synthesise(text, voice)
            )
        except Exception:
            log.exception("speech synthesis failed")
            return None

        pcm8 = resample.to_telephony()(pcm24)
        os.makedirs(directory, exist_ok=True)
        _discard_old(directory)
        stem = os.path.join(directory, uuid.uuid4().hex)
        path = stem + ".wav"
        with wave.open(path, "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(resample.WIDTH)
            out.setframerate(resample.TELEPHONY_RATE)
            out.writeframes(pcm8)

        log.info(
            "spoke %d chars as %.1fs of audio (%s)",
            len(text),
            resample.duration_ms(pcm8, resample.TELEPHONY_RATE) / 1000.0,
            path,
        )
        return stem

    async def frames_for(
        self, text: str, voice: Optional[str] = None
    ) -> List[bytes]:
        """Returns 20 ms frames of 8 kHz PCM, ready to write into a call."""
        if not (self.configured and text.strip()):
            return []
        try:
            pcm24 = await asyncio.get_event_loop().run_in_executor(
                None, lambda: self._synthesise(text, voice)
            )
        except Exception:
            log.exception("speech synthesis failed")
            return []

        # One resampler per utterance: state must not leak between sentences.
        pcm8 = resample.to_telephony()(pcm24)
        frames = [
            pcm8[i : i + protocol.FRAME_BYTES]
            for i in range(0, len(pcm8), protocol.FRAME_BYTES)
        ]
        # A short final frame would be sent as a malformed packet; pad it.
        if frames and len(frames[-1]) < protocol.FRAME_BYTES:
            frames[-1] = frames[-1].ljust(protocol.FRAME_BYTES, b"\x00")

        log.info(
            "spoke %d chars as %.1fs of audio (%d frames)",
            len(text),
            resample.duration_ms(pcm8, resample.TELEPHONY_RATE) / 1000.0,
            len(frames),
        )
        return frames

    def _synthesise(self, text: str, voice: Optional[str]) -> bytes:
        body = json.dumps(
            {
                "model": self._model,
                "voice": VOICES.get(voice or "", voice or DEFAULT_VOICE),
                "input": text,
                # Raw PCM avoids decoding a container on the PBX.
                "response_format": "pcm",
            }
        ).encode()
        request = urllib.request.Request(SPEECH_URL, data=body, method="POST")
        request.add_header("Authorization", "Bearer " + self._api_key)
        request.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.read()


def _discard_old(directory: str, older_than_s: int = 600) -> None:
    """Removes spoken sentences once Asterisk can no longer be playing them.

    A sentence cannot outlive the call it was spoken into, so ten minutes is
    generous. Deleting on a timer rather than after playback keeps this off the
    path that has to be fast, and leaves a recent file around to listen to when
    something sounds wrong.
    """
    cutoff = time.time() - older_than_s
    try:
        names = os.listdir(directory)
    except OSError:
        return
    for name in names:
        path = os.path.join(directory, name)
        try:
            if os.path.isfile(path) and os.path.getmtime(path) < cutoff:
                os.remove(path)
        except OSError:
            pass
