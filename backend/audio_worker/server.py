"""The AudioSocket server Asterisk streams live call audio to.

One TCP connection per call. This module owns the transport and the timing
measurements only — speech recognition and speech synthesis plug in through
[CallHandler], so the risky part (audio actually arriving, correctly timed,
correctly framed) can be proven before any API key exists.
"""

from __future__ import annotations

import asyncio
import collections
import logging
import time
from typing import Optional

from . import protocol
from .ami import Ami
from .transcriber import Transcriber
from .translate import code_of, name_of, same
from .tts import Speech

log = logging.getLogger("audio_worker")


class CallHandler:
    """What to do with a call's audio.

    Subclass this to add speech recognition. [on_audio] receives one 20 ms
    frame of 8 kHz signed-linear PCM; returning bytes from [next_playback]
    sends audio back into the call.
    """

    @property
    def should_end(self) -> bool:
        return False

    async def on_start(self, call_id: Optional[str]) -> None:
        pass

    async def on_audio(self, pcm: bytes) -> None:
        pass

    async def on_dtmf(self, digit: str) -> None:
        pass

    async def on_end(self, stats: "CallStats") -> None:
        pass

    async def hangup(self) -> None:
        """Terminate the real telephony channel, when this handler owns it."""
        pass

    async def next_playback(self) -> Optional[bytes]:
        """Audio to play into the call, or None. Called once per frame."""
        return None

    def primer(self) -> list:
        """Frames to send the moment the stream identifies itself.

        Only a tap needs any. See [PRIMER].
        """
        return []


# What a tap sends before anything else. Asterisk reads a tap's AudioSocket at
# moments of its own choosing, and a read that finds nothing waiting ("Failed to
# read header from AudioSocket: Resource temporarily unavailable") kills the
# channel. Steady silence covers the rest of the call, but its first frame left
# 20 ms after the stream opened, and about one call in twenty lost that race:
# the tap died with no frames received, which cost the call its captions and
# every typed reply. A fifth of a second sent at once leaves Asterisk something
# to find however early it looks. Nobody hears a tap, so the delay is free —
# which is not true of an assistant's call, whose stream sends none.
PRIMER = [b"\x00" * protocol.FRAME_BYTES] * 10


class AudioLevelHandler(CallHandler):
    """Temporary outgoing-media probe: levels only, no storage or recognition."""

    def __init__(self):
        self._frames = 0
        self._peak = 0.0

    async def on_audio(self, pcm):
        self._frames += 1
        self._peak = max(self._peak, protocol.rms(pcm))
        if self._frames % 50 == 0:
            log.info("outgoing media second=%d peak=%.4f", self._frames // 50, self._peak)
            self._peak = 0.0

    async def next_playback(self):
        # This link is the far-end observer typed speech depends on. Like a
        # caption tap it is a copy nobody hears, and like one it was killed at
        # startup by an Asterisk read that found nothing waiting.
        return b"\x00" * protocol.FRAME_BYTES

    def primer(self):
        return PRIMER


class EchoHandler(CallHandler):
    """Plays the caller's audio back to them after a short delay.

    This exists to prove the loop end to end: if the caller hears themselves
    through *our worker* rather than Asterisk's own echo application, then we
    can both read call audio and inject audio into a live call — which is
    exactly what captions and text-to-speech need.
    """

    def __init__(self, delay_ms: int = 400) -> None:
        self._queue: asyncio.Queue = asyncio.Queue()
        self._delay_frames = max(1, delay_ms // protocol.FRAME_MS)
        self._primed = 0

    async def on_audio(self, pcm: bytes) -> None:
        await self._queue.put(pcm)

    async def next_playback(self) -> Optional[bytes]:
        # Hold back a few frames so playback does not race ahead of capture.
        if self._primed < self._delay_frames:
            self._primed += 1
            return None
        if self._queue.empty():
            return None
        return await self._queue.get()


class CaptionHandler(CallHandler):
    """Turns a call's audio into live captions.

    Everything above this line is transport; everything the product needs sits
    here. The call keeps working if transcription fails — losing captions is
    bad, losing the call is worse.

    The captions connection is kept up for the whole call rather than tried
    once. A single "connection reset" from OpenAI at the start of a call used
    to leave that call with no captions at all and no word to the user about
    it. Now it connects in the background, retries, reconnects if it drops,
    and tells the phone while captions are not flowing.
    """

    # Seconds to wait before each further attempt; the last repeats until the
    # call ends. Quick at first, because the usual failure is a one-off reset.
    RETRY_DELAYS = (1, 2, 4, 8, 15)

    # After this many failed attempts in a row the phone is told captions are
    # unavailable rather than merely reconnecting. Retrying carries on.
    UNAVAILABLE_AFTER = 3

    # How often a live stream is checked for having dropped.
    CHECK_SECONDS = 1.0

    # Audio kept while there is no stream, then sent once it connects, so the
    # first words of a call — or of a reconnect — still become captions.
    BACKLOG_FRAMES = 250  # 5 seconds of 20 ms frames

    # What the phone shows while the other person is mid-sentence on a
    # translated call. Their words so far are in a language the user does not
    # read, so the phone is told only that someone is speaking.
    SPEAKING = "…"

    # A typed reply is translated inside the few seconds the phone waits to
    # hear that it was spoken, with speech synthesis still to come after it.
    REPLY_TRANSLATION_SECONDS = 4.0

    def __init__(
        self,
        language=None,
        ami=None,
        registry=None,
        speech=None,
        play=None,
        language_for=None,
        suggester=None,
        translator=None,
        their_language_for=None,
        on_stream_end=None,
    ):
        self._language = language
        # Told when this call's audio stream ends, with this handler. The
        # stream ending is not the call ending: Asterisk sometimes drops a tap
        # while the two people are still talking, and whoever is listening here
        # can put it back.
        self._on_stream_end = on_stream_end
        # Translation between the two halves of the call. [_reading] is the
        # language the user reads; [_their] is the one the other person
        # speaks, which only the phone knows — it comes from the contact, and
        # the user can change it mid-call. Nothing is translated until both are
        # known and differ.
        self._translator = translator
        self._reading = None
        self._their = None
        # The phone may name the other person's language before the call's
        # audio reaches us, so there is no handler yet to tell. This asks for
        # anything it said in the meantime.
        self._their_language_for = their_language_for
        self._partial_shown = False
        # Offers three short replies after each thing the other person says.
        # Only the latest request matters; an older one still running is
        # dropped when a new line arrives.
        self._suggester = suggester
        self._suggesting: Optional[asyncio.Future] = None
        # Looks up the language this line's user reads (ISO 639-1), so the
        # captions are transcribed in it rather than guessed: an unguided
        # transcriber turned faint English into other languages and scripts.
        # Blocking, so it runs in a thread, off the loop reading call audio.
        self._language_for = language_for
        self._ami = ami
        self._registry = registry
        self._speech = speech
        self._speech_files = []
        self._play = play
        self._stt = None
        # The language the live stream was opened in, to notice when it is no
        # longer the one wanted.
        self._stt_hint = None
        self._extension = None
        self._playback: "asyncio.Queue[bytes]" = asyncio.Queue()
        self.lines = []
        self._live = False
        self._keeper: Optional[asyncio.Future] = None
        self._backlog = collections.deque(maxlen=self.BACKLOG_FRAMES)
        # What the phone was last told about captions; None until something
        # went wrong, because captions working is what it assumes.
        self._announced: Optional[str] = None

    async def on_start(self, call_id):
        self._extension = protocol.extension_from_call_id(call_id)
        if self._extension:
            log.info("captions will be delivered to %s", self._extension)
        else:
            log.warning("no extension in call id %s — captions stay in the log", call_id)

        if self._registry is not None and self._extension:
            self._registry[self._extension] = self

        if self._their_language_for is not None and self._extension:
            try:
                waiting = self._their_language_for(self._extension) or {}
            except Exception:
                log.warning("could not read the call's languages", exc_info=True)
                waiting = {}
            self._their = code_of(waiting.get("their")) or self._their
            self._reading = code_of(waiting.get("reading")) or self._reading

        # In the background: connecting to OpenAI can take seconds, and this
        # runs inside the loop that reads the call's audio. Waiting here held
        # up every frame behind it.
        self._live = True
        self._keeper = asyncio.ensure_future(self._keep_captions())

    async def on_audio(self, pcm):
        stt = self._stt
        if stt is not None and stt.connected:
            await stt.feed(pcm)
        else:
            self._backlog.append(pcm)

    async def _keep_captions(self):
        """Keeps a transcription stream open for as long as the call lasts."""
        failures = 0
        if self._language_for is not None and self._extension:
            try:
                wanted = await asyncio.to_thread(self._language_for, self._extension)
            except Exception:
                log.warning("could not look up the caption language", exc_info=True)
                wanted = None
            if wanted:
                self._language = wanted
                # What the phone said about this call is newer than the cloud.
                self._reading = self._reading or code_of(wanted)
                log.info("captions for %s in %s", self._extension, wanted)
        try:
            while self._live:
                stt = self._stt
                if stt is not None and stt.connected:
                    await asyncio.sleep(self.CHECK_SECONDS)
                    continue
                if stt is not None:
                    log.warning("captions dropped mid-call; reconnecting")
                    self._stt = None
                    await stt.close()
                    await self._announce("reconnecting")

                hint = self._hint()
                stt = Transcriber(
                    on_partial=self._on_partial,
                    on_final=self._on_final,
                    language=hint,
                )
                if not getattr(stt, "configured", True):
                    # No key: retrying cannot help.
                    await stt.close()
                    await self._announce("unavailable")
                    return
                try:
                    started = await stt.start()
                except Exception:
                    # An uncaught failure here once tore down the whole tap,
                    # unregistering the call — so typed replies failed too.
                    log.warning("captions could not connect", exc_info=True)
                    started = False
                if not self._live:
                    await stt.close()
                    return
                if started and hint != self._hint():
                    # The phone named the other person's language while this
                    # was connecting. Listening in the wrong one is how faint
                    # speech became words in a language nobody was speaking.
                    await stt.close()
                    continue
                if started:
                    # Catch up on what was said while there was no stream.
                    while self._backlog:
                        await stt.feed(self._backlog.popleft())
                    self._stt = stt
                    self._stt_hint = hint
                    if failures:
                        log.info("captions connected after %d failed attempt(s)", failures)
                    failures = 0
                    await self._announce("live")
                    continue

                await stt.close()
                failures += 1
                await self._announce(
                    "unavailable"
                    if failures >= self.UNAVAILABLE_AFTER
                    else "reconnecting"
                )
                delay = self.RETRY_DELAYS[
                    min(failures, len(self.RETRY_DELAYS)) - 1
                ]
                log.warning(
                    "captions attempt %d failed; trying again in %ss", failures, delay
                )
                await asyncio.sleep(delay)
        except asyncio.CancelledError:
            raise
        except Exception:
            log.exception("the captions connection gave up unexpectedly")

    def _hint(self):
        """The language the transcriber is told to expect.

        The other person's once the phone has named it; until then the user's
        own, which is what it was before calls were translated.
        """
        return self._their or self._language

    def _translating(self) -> bool:
        """True while the two people on this call use different languages."""
        return bool(
            self._translator is not None
            and self._their
            and self._reading
            and not same(self._their, self._reading)
        )

    async def set_languages(self, their=None, reading=None):
        """What the phone says about the two languages on this call.

        Sent when the call starts and again whenever the user changes the other
        person's language on the call screen.
        """
        self._reading = code_of(reading) or self._reading
        their = code_of(their)
        if not their or their == self._their:
            return
        self._their = their
        log.info("the person %s called speaks %s", self._extension, their)

        stt = self._stt
        if stt is None or self._stt_hint == self._hint():
            return
        # Listen in the new language from here on. Dropping the stream, rather
        # than marking it dropped, lets the keeper open the next one without
        # telling the phone captions failed — nothing did.
        self._stt = None
        await stt.close()

    async def _for_reading(self, text):
        """What the user reads for [text], and the language it was said in when
        that is not the one they read it in."""
        if not self._translating():
            return text, None
        their = self._their
        try:
            translated = await asyncio.to_thread(
                self._translator.translate, text, their, self._reading
            )
        except Exception:
            log.warning("caption translation failed", exc_info=True)
            translated = None
        # The words as spoken beat no caption at all.
        return (translated, their) if translated else (text, None)

    async def _for_them(self, text, voice=None):
        """[text] as it is spoken: in the other person's language, in the
        grammar of the [voice] that will say it."""
        if not self._translating():
            return text
        try:
            translated = await asyncio.to_thread(
                self._translator.translate,
                text,
                self._reading,
                self._their,
                True,
                self.REPLY_TRANSLATION_SECONDS,
                voice,
            )
        except Exception:
            log.warning("reply translation failed", exc_info=True)
            translated = None
        if not translated:
            # What the app did before calls were translated. The other person
            # hearing the user's own words beats them hearing nothing.
            log.warning("speaking a reply as typed: it could not be translated")
        return translated or text

    async def _announce(self, state):
        """Tells the phone whether captions are flowing.

        Only changes are sent, and "live" only after a problem: a call whose
        captions simply work never sees a status at all.
        """
        if state == self._announced or (state == "live" and self._announced is None):
            return
        self._announced = state
        if not (self._ami and self._extension):
            return
        try:
            await self._ami.send_caption(
                self._extension, {"type": "caption_status", "state": state}
            )
        except Exception:
            log.debug("caption status delivery failed", exc_info=True)

    # A tap is a copy of the call, so nobody hears this. It is sent anyway
    # because Asterisk reads the AudioSocket at moments of its own choosing,
    # and a read that finds nothing waiting ("Failed to read header from
    # AudioSocket: Resource temporarily unavailable") kills the channel — the
    # call then had no captions and nowhere to send typed speech.
    KEEPALIVE = b"\x00" * protocol.FRAME_BYTES

    def primer(self):
        return PRIMER

    @classmethod
    def for_speech_only(cls, extension, their=None, reading=None, **kwargs):
        """A handler with no audio stream behind it, which can only speak.

        For a call whose captions stream is down. Typed speech never travelled
        over that stream — it is played into the call through ARI — so there is
        no reason for the two to fail together, and for a person who cannot
        speak the reply matters more than the caption.
        """
        handler = cls(**kwargs)
        handler._extension = extension
        handler._their = code_of(their)
        handler._reading = code_of(reading)
        return handler

    @property
    def extension(self):
        return self._extension

    @property
    def languages(self):
        """(their, reading) as far as this call learned them."""
        return self._their, self._reading

    async def next_playback(self):
        """Audio to push into the call — typed speech, or silence to keep the
        link readable."""
        if self._playback.empty():
            return self.KEEPALIVE
        return await self._playback.get()

    async def say(self, text, voice=None, to=None) -> bool:
        """Speaks [text] into this call, on the user's behalf.

        [to] is the other person's language as the phone knows it. Every reply
        carries it, so one that outruns the message naming the language is
        still spoken in the right one.

        Two calls need two different routes, and the difference is not
        cosmetic:

        * A real two-party call is tapped from the outside. The AudioSocket
          carries a *copy* of the call, so audio written back into it is heard
          by nobody. The speech has to be played into the bridge where the two
          people actually are.
        * Extension 601 runs AudioSocket in the dialplan, so that socket is the
          call. Writing frames into it is exactly right.

        The bridge route is tried first and the frame queue catches the rest,
        which covers both without the handler needing to know which it is.
        """
        if self._speech is None:
            return False

        if to:
            await self.set_languages(their=to)
        # The other person hears [aloud]; the transcript keeps what the user
        # actually typed, which is also what their phone shows them.
        aloud = await self._for_them(text, voice)

        if self._play is not None:
            stem = await self._speech.wav_for(aloud, voice)
            if stem:
                self._speech_files.append(stem + ".wav")
            if stem and await self._play(self._extension, stem):
                self._remember(text)
                return True

        frames = await self._speech.frames_for(aloud, voice)
        if not frames:
            return False
        for frame in frames:
            await self._playback.put(frame)
        self._remember(text)
        return True

    def _remember(self, text):
        # Their own words belong in the transcript too, or the call history
        # only shows half the conversation.
        self.lines.append("You: " + text)

    async def on_end(self, stats):
        # Only its own entry: once a dead tap has been replaced, the handler
        # registered for this extension is the replacement's.
        if self._registry is not None and self._registry.get(self._extension) is self:
            self._registry.pop(self._extension, None)
        self._live = False
        if self._keeper is not None:
            self._keeper.cancel()
            try:
                await self._keeper
            except (asyncio.CancelledError, Exception):
                pass
            self._keeper = None
        if self._suggesting is not None:
            self._suggesting.cancel()
            self._suggesting = None
        if self._stt is not None:
            await self._stt.close()
            self._stt = None
        self._backlog.clear()
        import os
        for path in self._speech_files:
            try:
                os.remove(path)
            except FileNotFoundError:
                pass
        self._speech_files.clear()
        self.lines.clear()
        if self._on_stream_end is not None:
            try:
                await self._on_stream_end(self)
            except Exception:
                log.warning("could not report the end of a stream", exc_info=True)

    async def _on_partial(self, text):
        if not self._translating():
            await self._deliver("partial", text)
            return
        # Half a sentence in a language the user does not read is noise, and
        # translating every fragment would cost a request per word. Once per
        # turn the phone is told someone is speaking; the sentence follows.
        if not self._partial_shown:
            self._partial_shown = True
            await self._deliver("partial", self.SPEAKING)

    async def _on_final(self, text):
        log.debug("caption received")
        self._partial_shown = False
        # Awaited here, in the transcriber's own reader, so captions reach the
        # phone in the order they were said however long each translation took.
        text, source = await self._for_reading(text)
        self.lines.append(text)
        await self._deliver("final", text, source)
        self._refresh_suggestions()

    def _refresh_suggestions(self):
        if not (self._suggester is not None and self._ami and self._extension):
            return
        if self._suggesting is not None and not self._suggesting.done():
            self._suggesting.cancel()
        self._suggesting = asyncio.ensure_future(self._suggest(list(self.lines)))

    async def _suggest(self, lines):
        """Asks for replies off the audio loop and sends them to the phone."""
        try:
            if self._translating():
                # The user reads these before choosing one, so they are written
                # in the user's language and translated when spoken, like
                # anything else they send.
                replies = await asyncio.to_thread(
                    self._suggester.suggest, lines, name_of(self._reading)
                )
            else:
                replies = await asyncio.to_thread(self._suggester.suggest, lines)
        except asyncio.CancelledError:
            raise
        except Exception:
            log.debug("suggested replies failed", exc_info=True)
            return
        if not (replies and self._live):
            return
        try:
            await self._ami.send_caption(
                self._extension, {"type": "suggestions", "items": replies}
            )
        except Exception:
            log.debug("suggestion delivery failed", exc_info=True)

    async def _deliver(self, kind, text, source=None):
        """Pushes a caption to the phone as SIP MESSAGE.

        Delivery is best effort on purpose. A caption that fails to send must
        never disturb the call it is describing.

        [source] is the language a translated caption was said in, so the
        phone can say it was translated. The words as spoken are not sent.
        """
        if not (self._ami and self._extension and text):
            return
        payload = {"type": "caption", "kind": kind, "text": text}
        if source:
            # "src", not "from": on this link "from" is an extension.
            payload["src"] = source
        try:
            await self._ami.send_caption(self._extension, payload)
        except Exception:
            log.debug("caption delivery failed", exc_info=True)


class RoutedHandler(CallHandler):
    """Defers to the right handler once the call identifies itself.

    AudioSocket sends its UUID *after* connecting, so at the moment a connection
    opens we do not yet know whether this is a user's call to caption or a call
    the assistant placed. This stands in until the UUID arrives and then gets out
    of the way.
    """

    def __init__(self, choose) -> None:
        self._choose = choose
        self._handler: CallHandler = CallHandler()

    @property
    def should_end(self):
        return self._handler.should_end

    async def on_start(self, call_id):
        self._handler = self._choose(call_id)
        await self._handler.on_start(call_id)

    async def on_audio(self, pcm):
        await self._handler.on_audio(pcm)

    async def on_dtmf(self, digit):
        await self._handler.on_dtmf(digit)

    async def next_playback(self):
        return await self._handler.next_playback()

    def primer(self):
        return self._handler.primer()

    async def hangup(self):
        await self._handler.hangup()

    async def on_end(self, stats):
        await self._handler.on_end(stats)


class CallStats:
    """Enough detail to tell a healthy media path from a broken one."""

    def __init__(self) -> None:
        self.call_id: Optional[str] = None
        self.frames = 0
        self.bytes = 0
        self.silent_frames = 0
        self.short_frames = 0
        self.peak_level = 0.0
        self.started = time.monotonic()
        self.first_audio: Optional[float] = None
        self._last_frame: Optional[float] = None
        self.max_gap_ms = 0.0
        self.total_gap_ms = 0.0
        self.gaps = 0

    def record(self, pcm: bytes) -> None:
        now = time.monotonic()
        if self.first_audio is None:
            self.first_audio = now
        if self._last_frame is not None:
            gap = (now - self._last_frame) * 1000.0
            self.max_gap_ms = max(self.max_gap_ms, gap)
            self.total_gap_ms += gap
            self.gaps += 1
        self._last_frame = now

        self.frames += 1
        self.bytes += len(pcm)
        if len(pcm) != protocol.FRAME_BYTES:
            self.short_frames += 1

        level = protocol.rms(pcm)
        self.peak_level = max(self.peak_level, level)
        if level < 0.001:
            self.silent_frames += 1

    @property
    def duration(self) -> float:
        return time.monotonic() - self.started

    @property
    def mean_gap_ms(self) -> float:
        return self.total_gap_ms / self.gaps if self.gaps else 0.0

    def summary(self) -> str:
        pct_silent = (100.0 * self.silent_frames / self.frames) if self.frames else 0.0
        return (
            "call {id} ended after {dur:.1f}s | {frames} frames, {kb:.1f} kB | "
            "gap mean {mean:.1f}ms max {mx:.1f}ms | peak level {peak:.3f} | "
            "silent {silent:.0f}% | malformed {short}"
        ).format(
            id=self.call_id or "?",
            dur=self.duration,
            frames=self.frames,
            kb=self.bytes / 1024.0,
            mean=self.mean_gap_ms,
            mx=self.max_gap_ms,
            peak=self.peak_level,
            silent=pct_silent,
            short=self.short_frames,
        )

    def verdict(self) -> str:
        """A plain-language read on whether the media path is healthy."""
        if self.frames == 0:
            return "NO AUDIO — Asterisk connected but sent nothing."
        if self.silent_frames == self.frames:
            return (
                "SILENCE — frames arrived but every one was empty. The call "
                "reached the worker; the caller's audio did not reach the call."
            )
        if self.mean_gap_ms > protocol.FRAME_MS * 2:
            return "CHOPPY — frames arrived far slower than 20ms apart."
        if self.short_frames:
            return "MALFORMED — some frames were not 320 bytes."
        return "HEALTHY — continuous, correctly framed, non-silent audio."


class AudioSocketServer:
    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 9092,
        handler_factory=EchoHandler,
    ) -> None:
        self.host = host
        self.port = port
        self._handler_factory = handler_factory
        self._calls = 0

    async def serve_forever(self) -> None:
        server = await asyncio.start_server(self._on_connection, self.host, self.port)
        addr = ", ".join(str(s.getsockname()) for s in server.sockets or [])
        log.info("AudioSocket worker listening on %s", addr)
        async with server:
            await server.serve_forever()

    async def _on_connection(
        self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
    ) -> None:
        self._calls += 1
        peer = writer.get_extra_info("peername")
        stats = CallStats()
        handler = self._handler_factory()
        log.info("call %d: connection from %s", self._calls, peer)

        pump = asyncio.ensure_future(self._playback_pump(handler, writer))
        try:
            await self._read_loop(reader, handler, stats, writer)
        except asyncio.IncompleteReadError:
            log.info("call %s: stream closed by Asterisk", stats.call_id or "?")
        except Exception:
            log.exception("call %s: reader failed", stats.call_id or "?")
        finally:
            pump.cancel()
            try:
                await pump
            except asyncio.CancelledError:
                pass
            await handler.on_end(stats)
            log.info("%s", stats.summary())
            log.info("verdict: %s", stats.verdict())
            writer.close()

    async def _read_loop(
        self,
        reader: asyncio.StreamReader,
        handler: CallHandler,
        stats: CallStats,
        writer: Optional[asyncio.StreamWriter] = None,
    ) -> None:
        while True:
            header = await reader.readexactly(protocol.HEADER_SIZE)
            kind, length = protocol.HEADER.unpack(header)
            payload = await reader.readexactly(length) if length else b""
            message = protocol.Message(kind, payload)

            if message.kind == protocol.TYPE_UUID:
                stats.call_id = message.call_id()
                log.info("call %s: started", stats.call_id)
                await handler.on_start(stats.call_id)
                primer = handler.primer()
                if primer and writer is not None:
                    writer.write(b"".join(protocol.encode_audio(f) for f in primer))
            elif message.is_audio:
                stats.record(payload)
                await handler.on_audio(payload)
                # A heartbeat every 5s, so a long call does not go quiet in
                # the log and leave you wondering whether it is still alive.
                if stats.frames % 250 == 0:
                    log.info(
                        "call %s: %ds, %d frames, peak %.3f",
                        stats.call_id,
                        int(stats.duration),
                        stats.frames,
                        stats.peak_level,
                    )
            elif message.kind == protocol.TYPE_DTMF:
                digit = payload.decode("ascii", "replace")
                log.debug("DTMF received")
                await handler.on_dtmf(digit)
            elif message.is_terminate:
                log.info("call %s: terminate", stats.call_id)
                return
            elif message.kind == protocol.TYPE_ERROR:
                log.warning("call %s: %s", stats.call_id, message.describe())
            else:
                log.debug("call %s: %s", stats.call_id, message.describe())

    async def _playback_pump(
        self, handler: CallHandler, writer: asyncio.StreamWriter
    ) -> None:
        """Sends audio into the call on a steady 20 ms cadence.

        Asterisk expects playback paced like real time; bursting frames makes
        the audio arrive garbled.
        """
        tick = protocol.FRAME_MS / 1000.0
        next_at = time.monotonic()
        while True:
            next_at += tick
            await asyncio.sleep(max(0.0, next_at - time.monotonic()))
            if handler.should_end:
                await handler.hangup()
                writer.close()
                return
            pcm = await handler.next_playback()
            if not pcm:
                continue
            try:
                writer.write(protocol.encode_audio(pcm))
                await writer.drain()
            except (ConnectionResetError, BrokenPipeError):
                return
