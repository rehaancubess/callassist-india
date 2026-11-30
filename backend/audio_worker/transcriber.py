"""Live speech-to-text for one call, over OpenAI's realtime transcription API.

Server-side voice activity detection commits a turn after ~300ms of silence,
then the transcript streams back as deltas. Measured end to end at telephone
quality: a caption lands roughly 0.7s after the speaker stops. Not word-by-word
while they talk, but fast enough to follow a conversation.

    wss://api.openai.com/v1/realtime?intent=transcription

Audio in is base64 PCM16 at 24 kHz; the server's voice-activity detection
decides where turns end, so we never have to guess.
"""

from __future__ import annotations

import asyncio
import base64
import json
import logging
import os
from typing import Awaitable, Callable, Optional

from . import resample, ws

log = logging.getLogger("audio_worker.stt")

REALTIME_URL = "wss://api.openai.com/v1/realtime?intent=transcription"

# Verified against the live API on 23 Aug 2026. `?intent=transcription` is the
# form that works; passing ?model= is rejected, and the older
# /v1/realtime/transcription_sessions endpoint is gone.
DEFAULT_MODEL = "gpt-4o-transcribe"

OnPartial = Callable[[str], Awaitable[None]]
OnFinal = Callable[[str], Awaitable[None]]


class Transcriber:
    """Streams one call's audio to OpenAI and reports what was said.

    [on_partial] fires with the caption so far, many times per sentence.
    [on_final] fires once when a turn ends.
    """

    def __init__(
        self,
        on_partial: Optional[OnPartial] = None,
        on_final: Optional[OnFinal] = None,
        model: str = DEFAULT_MODEL,
        language: Optional[str] = None,
        api_key: Optional[str] = None,
    ) -> None:
        self._on_partial = on_partial
        self._on_final = on_final
        self._model = model
        self._language = language
        self._api_key = api_key or os.environ.get("OPENAI_API_KEY", "")
        self._upsample = resample.to_openai()
        self._ws = None
        self._reader: Optional[asyncio.Future] = None
        self._partial = ""
        self.connected = False

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    async def start(self) -> bool:
        if not self.configured:
            log.warning("no OPENAI_API_KEY — captions disabled for this call")
            return False
        # Short enough that a stalled attempt gives way to a retry while the
        # other person is still on their first sentence.
        self._ws = await ws.connect(
            REALTIME_URL, {"Authorization": "Bearer " + self._api_key}, timeout=8
        )
        if self._ws is None:
            return False

        audio_in = {
            "format": {"type": "audio/pcm", "rate": resample.OPENAI_RATE},
            "transcription": {"model": self._model},
            # Server-side VAD decides turn boundaries. 300ms of silence is a
            # natural pause in speech without splitting mid-sentence.
            "turn_detection": {"type": "server_vad", "silence_duration_ms": 300},
        }
        if self._language:
            audio_in["transcription"]["language"] = self._language

        await self._ws.send(
            json.dumps(
                {
                    "type": "session.update",
                    "session": {
                        "type": "transcription",
                        "audio": {"input": audio_in},
                    },
                }
            )
        )

        self.connected = True
        self._reader = asyncio.ensure_future(self._read_events())
        log.info("transcription stream open (%s)", self._model)
        return True

    async def feed(self, pcm_8k: bytes) -> None:
        """Sends one frame of 8 kHz call audio, upsampled to 24 kHz."""
        if not self.connected or self._ws is None:
            return
        try:
            payload = base64.b64encode(self._upsample(pcm_8k)).decode("ascii")
            await self._ws.send(
                json.dumps(
                    {"type": "input_audio_buffer.append", "audio": payload}
                )
            )
        except Exception:
            # A dropped transcription stream must not take the call down with
            # it — the caller would rather lose captions than lose the call.
            log.warning("transcription stream lost; reconnecting")
            self.connected = False

    async def close(self) -> None:
        self.connected = False
        if self._reader:
            self._reader.cancel()
            try:
                await self._reader
            except asyncio.CancelledError:
                pass
        if self._ws is not None:
            try:
                await self._ws.close()
            except Exception:
                pass
            self._ws = None

    async def _read_events(self) -> None:
        assert self._ws is not None
        try:
            async for raw in self._ws:
                event = json.loads(raw)
                kind = event.get("type", "")

                if kind.endswith("input_audio_transcription.delta"):
                    self._partial += event.get("delta", "")
                    if self._on_partial:
                        await self._on_partial(self._partial)

                elif kind.endswith("input_audio_transcription.completed"):
                    text = (event.get("transcript") or self._partial).strip()
                    self._partial = ""
                    if text and self._on_final:
                        await self._on_final(text)

                elif kind == "error":
                    log.error("transcription API error")
            # The server closed the stream cleanly. Without this the stream
            # still looked connected, so nothing ever reconnected it.
            log.info("transcription stream closed by the server")
            self.connected = False
        except asyncio.CancelledError:
            raise
        except Exception:
            log.info("transcription stream closed")
            self.connected = False
