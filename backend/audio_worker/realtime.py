"""A spoken conversation between OpenAI's realtime model and a phone call.

This is the assistant: the user writes down what they need, CallCentral rings
the shop or the clinic, and this holds the conversation. Audio flows both ways
at once — the model hears the other person while it is still speaking, which is
what lets it stop when interrupted.

    call ──8 kHz──► upsample ──24 kHz──► model
    call ◄─8 kHz─── downsample ◄─24 kHz── model

Telephone audio is 8 kHz and the model works at 24 kHz, so both directions are
resampled with the same tested code the captions use.

Being interrupted matters more than it sounds. On a real call people talk over
each other constantly — "yeah, yeah, go on" — and an assistant that finishes its
sentence regardless is unbearable to talk to. When the model hears speech start,
whatever it had queued to say is thrown away.
"""

from __future__ import annotations

import asyncio
import base64
import json
import logging
import os
import time
from typing import Awaitable, Callable, List, Optional

from . import companding, protocol, resample, ws

log = logging.getLogger("audio_worker.realtime")

REALTIME_URL = "wss://api.openai.com/v1/realtime?model={}"
DEFAULT_MODEL = "gpt-realtime-2.1"
# marin holds one voice through a call; alloy was heard turning into a
# different-sounding speaker partway through (2026-09-18).
DEFAULT_VOICE = "marin"

# How long to keep the line open after the assistant's last frame of audio was
# taken for playback. Asterisk is still playing it out when our queue empties.
END_TAIL_SECONDS = 1.2

# How many times the other person starting to talk can put off a hang-up the
# model asked for. Enough for "oh, one more thing"; not so many that a noisy
# line keeps a finished call open.
END_DEFERRALS = 2

# What the model is asked for when it tries to hang up on somebody who has just
# finished talking. It is told to say goodbye before end_call and usually does;
# on 2026-09-20 it did not. The person answered its question, it called
# end_call with nothing said, and the line dropped under them mid-thought.
GOODBYE = (
    "The other person has just finished speaking and this call is about to "
    "end. In the language you have been speaking with them, acknowledge what "
    "they said in a few words if it needs it, then thank them and say goodbye. "
    "One or two short sentences. Ask nothing and say nothing else."
)

# How long the goodbye asked for above gets to arrive before the call ends
# without it. A model that never answers must not hold a stranger's line open.
GOODBYE_SECONDS = 6.0

# How long the end of a call waits for the other person's last words to come
# back as text. Transcription trails the audio by a second or two, and the
# summary is written from the transcript: a call cut the moment they finished
# speaking was reported as "no answer was received" with the answer unheard.
SETTLE_SECONDS = 3.0

OnSaid = Callable[[str, str], Awaitable[None]]


class RealtimeVoice:
    """One live conversation with the model, in call-ready audio."""

    def __init__(
        self,
        instructions: str,
        voice: str = DEFAULT_VOICE,
        model: str = DEFAULT_MODEL,
        api_key: Optional[str] = None,
        on_said: Optional[OnSaid] = None,
        greet_first: bool = True,
        companding_flavour: str = "pcma",
    ) -> None:
        self._instructions = instructions
        self._voice = voice
        self._model = model
        self._api_key = api_key or os.environ.get("OPENAI_API_KEY", "")
        self._on_said = on_said
        self._greet_first = greet_first
        # When audio was last taken for playback, so the call is not cut while
        # the last words are still coming out of the far end's earpiece.
        self._last_frame_at = time.monotonic()
        self.end_requested = False
        self._end_deferrals = 0
        # True once the assistant has spoken since the other person last did.
        # An end_call that arrives while it is False has no goodbye behind it:
        # the last thing on the line was them talking.
        self._spoke_since_them = False
        self._goodbye_asked = False
        self._saying_goodbye = False
        # Turns the other person has finished that are not text yet.
        self._awaiting_text = 0

        # G.711 at 8 kHz when we can: the call is 8 kHz, so resampling it up
        # to 24 kHz adds nothing the model can use, and bringing the reply back
        # down is where the audio picks up its harshness. Falling back to
        # 24 kHz PCM keeps this working on an interpreter without audioop.
        self._codec = (
            companding.Companding(companding_flavour)
            if companding.available()
            else None
        )
        self._up = resample.to_openai() if self._codec is None else None
        self._down = resample.to_telephony() if self._codec is None else None
        self._ws = None
        self._reader: Optional[asyncio.Future] = None
        self._out: "asyncio.Queue[bytes]" = asyncio.Queue()
        self._tail = b""
        self._said = ""
        self.connected = False
        # Everything either side said, in order, for the call summary.
        self.transcript: List[str] = []

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    @property
    def _audio_format(self) -> dict:
        if self._codec is not None:
            return {"type": self._codec.wire_format}
        return {"type": "audio/pcm", "rate": resample.OPENAI_RATE}

    # --- Lifecycle -----------------------------------------------------------

    async def start(self) -> bool:
        if not self.configured:
            log.warning("no OPENAI_API_KEY — the assistant cannot speak")
            return False

        self._ws = await ws.connect(
            REALTIME_URL.format(self._model),
            {"Authorization": "Bearer " + self._api_key},
        )
        if self._ws is None:
            return False

        await self._send(
            {
                "type": "session.update",
                "session": {
                    "type": "realtime",
                    "instructions": self._instructions,
                    "tools": [{"type": "function", "name": "end_call",
                        "description": "Hang up now. Only call this after your goodbye has been said in full in this turn (for example 'Thank you, have a good day. Bye!'). It drops the line immediately, so anything not yet said is never heard. Never call it after announcing something you have not said yet, while waiting for an answer, or on hold.",
                        "parameters": {"type": "object", "properties": {}, "additionalProperties": False}}],
                    "audio": {
                        "input": {
                            "format": self._audio_format,
                            "transcription": {"model": "gpt-4o-transcribe"},
                            # Phone audio held close to the mouth. Faint,
                            # noisy callers were being "heard" as Japanese or
                            # gibberish, and the assistant answered that.
                            "noise_reduction": {"type": "near_field"},
                            # Long enough that a person thinking mid-sentence is
                            # not treated as having finished. Phone conversation
                            # has more silence in it than a voice assistant does.
                            "turn_detection": {
                                "type": "server_vad",
                                "silence_duration_ms": 600,
                            },
                        },
                        "output": {
                            "format": self._audio_format,
                            "voice": self._voice,
                        },
                    },
                },
            }
        )

        self.connected = True
        self._reader = asyncio.ensure_future(self._read())
        if self._greet_first:
            # The assistant placed this call, so it speaks first. Waiting for
            # the other person to say something into silence is worse.
            await self._send({"type": "response.create"})
        log.info(
            "assistant connected (%s, voice %s, %s)",
            self._model,
            self._voice,
            self._audio_format.get("type"),
        )
        return True

    async def close(self) -> None:
        self.connected = False
        if self._reader is not None:
            self._reader.cancel()
            try:
                await self._reader
            except (asyncio.CancelledError, Exception):
                pass
        if self._ws is not None:
            try:
                await self._ws.close()
            except Exception:
                pass
            self._ws = None

    # --- Audio ---------------------------------------------------------------

    async def feed(self, pcm8: bytes) -> None:
        """Passes one 20 ms frame of call audio to the model."""
        if not self.connected:
            return
        try:
            outgoing = (
                self._codec.to_wire(pcm8) if self._codec else self._up(pcm8)
            )
            await self._send(
                {
                    "type": "input_audio_buffer.append",
                    "audio": base64.b64encode(outgoing).decode(),
                }
            )
        except Exception:
            log.debug("could not send audio to the model", exc_info=True)

    async def next_frame(self) -> Optional[bytes]:
        """The next 20 ms of what the assistant is saying, if any."""
        if self._out.empty():
            return None
        self._last_frame_at = time.monotonic()
        return await self._out.get()

    def _queue(self, pcm8: bytes) -> None:
        """Cuts model audio into exact frames, keeping the remainder.

        Deltas do not arrive on frame boundaries, so a leftover part-frame is
        carried into the next delta rather than padded with silence — padding
        every delta would insert a click into every few milliseconds of speech.
        """
        data = self._tail + pcm8
        size = protocol.FRAME_BYTES
        whole = len(data) - (len(data) % size)
        for at in range(0, whole, size):
            self._out.put_nowait(data[at : at + size])
        self._tail = data[whole:]

    def _stop_speaking(self) -> None:
        """Drops whatever was queued, because the other person started talking."""
        dropped = 0
        while not self._out.empty():
            self._out.get_nowait()
            dropped += 1
        self._tail = b""
        if dropped:
            log.debug("interrupted: dropped %d frames", dropped)

    # --- Events --------------------------------------------------------------

    async def _send(self, event: dict) -> None:
        if self._ws is not None:
            await self._ws.send(json.dumps(event))

    async def _read(self) -> None:
        try:
            async for raw in self._ws:
                await self._on_event(json.loads(raw))
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            log.warning("the assistant's connection dropped: %s", exc)
        finally:
            self.connected = False

    async def _on_event(self, event: dict) -> None:
        kind = event.get("type", "")

        # Audio the model is speaking. The event was renamed between the beta
        # and GA APIs, so both spellings are accepted.
        if kind in ("response.output_audio.delta", "response.audio.delta"):
            delta = event.get("delta")
            if delta:
                self._spoke_since_them = True
                raw = base64.b64decode(delta)
                self._queue(
                    self._codec.from_wire(raw) if self._codec else self._down(raw)
                )
            return

        if kind == "input_audio_buffer.committed":
            self._awaiting_text += 1
            return

        if kind == "conversation.item.input_audio_transcription.failed":
            self._awaiting_text = max(0, self._awaiting_text - 1)
            return

        if kind == "input_audio_buffer.speech_started":
            self._spoke_since_them = False
            self._stop_speaking()
            # They are still talking, so this is not the end of the call yet:
            # hanging up on someone mid-sentence is the one ending that cannot
            # be apologised for. The model hears them and decides again.
            if self.end_requested and self._end_deferrals < END_DEFERRALS:
                self.end_requested = False
                self._end_deferrals += 1
                log.info("they kept talking — not hanging up yet")
            return

        if kind in (
            "response.output_audio_transcript.done",
            "response.audio_transcript.done",
        ):
            await self._remember("assistant", event.get("transcript", ""))
            return

        if kind == "conversation.item.input_audio_transcription.completed":
            self._awaiting_text = max(0, self._awaiting_text - 1)
            await self._remember("them", event.get("transcript", ""))
            return

        if kind == "response.done":
            response = event.get("response") or {}
            if self._saying_goodbye:
                # The goodbye we asked for, said or cut short by them talking
                # over it. Either way the call can end once it has played out.
                self._saying_goodbye = False
                self.end_requested = True
                return
            if response.get("status") == "completed":
                for item in response.get("output") or []:
                    if item.get("type") == "function_call" and item.get("name") == "end_call":
                        if self._spoke_since_them or self._goodbye_asked:
                            self.end_requested = True
                            log.info("the assistant asked to end the call")
                        else:
                            await self._ask_for_goodbye(item.get("call_id"))
            return

        if kind == "error":
            log.warning("assistant API error")

    async def _remember(self, who: str, text: str) -> None:
        said = (text or "").strip()
        if not said:
            return
        self.transcript.append("{}: {}".format(who, said))
        log.debug("conversation turn received (%s)", who)
        if self._on_said is not None:
            try:
                await self._on_said(who, said)
            except Exception:
                log.debug("could not report what was said", exc_info=True)

    async def _ask_for_goodbye(self, call_id) -> None:
        """Has the assistant say goodbye before a hang-up it asked for.

        Once a call: a model that skips it twice is not going to be talked
        into it, and the person on the line should not be kept there.
        """
        self._goodbye_asked = True
        self._saying_goodbye = True
        log.info("the assistant asked to end the call without a goodbye; asking for one")
        try:
            if call_id:
                await self._send(
                    {
                        "type": "conversation.item.create",
                        "item": {
                            "type": "function_call_output",
                            "call_id": call_id,
                            "output": json.dumps(
                                {"ended": False, "reason": "Say goodbye out loud first."}
                            ),
                        },
                    }
                )
            await self._send(
                {
                    "type": "response.create",
                    "response": {"instructions": GOODBYE, "tool_choice": "none"},
                }
            )
        except Exception:
            log.warning("could not ask for a goodbye", exc_info=True)
            self._give_up_on_goodbye()
            return
        asyncio.get_event_loop().call_later(GOODBYE_SECONDS, self._give_up_on_goodbye)

    def _give_up_on_goodbye(self) -> None:
        if self._saying_goodbye:
            self._saying_goodbye = False
            self.end_requested = True
            log.warning("no goodbye came; ending the call without one")

    async def settle(self, timeout: float = SETTLE_SECONDS) -> None:
        """Waits for the other person's last words to come back as text."""
        deadline = time.monotonic() + timeout
        while (
            self.connected
            and self._awaiting_text > 0
            and time.monotonic() < deadline
        ):
            await asyncio.sleep(0.05)

    @property
    def ready_to_end(self):
        if not (self.end_requested and self._out.empty()):
            return False
        # An empty queue means the last frames have been handed to Asterisk,
        # not that anybody has heard them: they are still in the channel's
        # playout, and hanging up here is what cut the goodbye off mid-word.
        # It also covers the gap between two audio deltas, which would
        # otherwise read as "finished speaking" for a fraction of a second.
        return time.monotonic() - self._last_frame_at >= END_TAIL_SECONDS

    # --- Steering ------------------------------------------------------------

    async def say(self, text: str) -> None:
        """Makes the assistant say something specific, now.

        Used when the user answers a question mid-call: their reply has to reach
        the conversation as a fact the assistant states, not as a new topic.
        """
        if not self.connected:
            return
        await self._send(
            {
                "type": "conversation.item.create",
                "item": {
                    "type": "message",
                    "role": "system",
                    "content": [{"type": "input_text", "text": text}],
                },
            }
        )
        await self._send({"type": "response.create"})
