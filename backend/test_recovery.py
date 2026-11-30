"""A tap Asterisk drops must not cost a call its captions and typed replies.

Seen on 2026-09-20 and twice before: Asterisk read a tap's AudioSocket before
the worker's first frame had arrived ("Failed to read header from AudioSocket:
Resource temporarily unavailable") and killed the channel with no frames
received. The phone call carried on. For the rest of it there were no captions,
and every typed reply was refused as "not on a call".
"""

import asyncio
import unittest
import uuid

from audio_worker import protocol
from audio_worker.ari import Ari
from audio_worker.assistant import AssistantHandler
from audio_worker.calls import CallWatcher
from audio_worker.server import (
    PRIMER,
    AudioLevelHandler,
    AudioSocketServer,
    CallHandler,
    CaptionHandler,
    RoutedHandler,
)
from test_speaking import FakeSpeech, run

EXTENSION = "8043513854"
CALL_UUID = uuid.UUID("00000000-0000-0000-0000-00" + EXTENSION)


class FakeWriter:
    def __init__(self):
        self.written = b""

    def write(self, data):
        self.written += data


class SomethingToReadFromTheFirstMoment(unittest.TestCase):
    def test_a_tap_sends_a_fifth_of_a_second_at_once(self):
        self.assertEqual(CaptionHandler(speech=FakeSpeech()).primer(), PRIMER)
        self.assertEqual(AudioLevelHandler().primer(), PRIMER)
        self.assertEqual(len(PRIMER) * protocol.FRAME_MS, 200)
        self.assertTrue(all(frame == b"\x00" * protocol.FRAME_BYTES for frame in PRIMER))

    def test_an_assistants_call_sends_none(self):
        # That stream is the call itself: a standing backlog there is delay in
        # every sentence the assistant says.
        self.assertIs(AssistantHandler.primer, CallHandler.primer)
        self.assertEqual(CallHandler().primer(), [])

    def test_it_goes_out_as_soon_as_the_stream_says_which_call_it_is(self):
        handler = RoutedHandler(lambda call_id: AudioLevelHandler())
        reader = asyncio.StreamReader(loop=asyncio.get_event_loop())
        reader.feed_data(protocol.encode(protocol.TYPE_UUID, CALL_UUID.bytes))
        reader.feed_data(protocol.encode_terminate())
        writer = FakeWriter()

        from audio_worker.server import CallStats

        run(AudioSocketServer()._read_loop(reader, handler, CallStats(), writer))
        self.assertEqual(
            writer.written, b"".join(protocol.encode_audio(f) for f in PRIMER)
        )


class WhenTheStreamEnds(unittest.TestCase):
    def test_whoever_is_listening_is_told_with_the_calls_languages(self):
        ended = []

        async def on_stream_end(handler):
            ended.append((handler.extension, handler.languages))

        handler = CaptionHandler(
            speech=FakeSpeech(),
            their_language_for=lambda ext: {"their": "hi", "reading": "en"},
            on_stream_end=on_stream_end,
        )
        handler.CHECK_SECONDS = 0.01
        run(handler.on_start(str(CALL_UUID)))
        run(handler.on_end(None))
        self.assertEqual(ended, [(EXTENSION, ("hi", "en"))])

    def test_a_dead_tap_does_not_unregister_its_replacement(self):
        live = {}
        old = CaptionHandler(registry=live, speech=FakeSpeech())
        new = CaptionHandler(registry=live, speech=FakeSpeech())
        run(old.on_start(str(CALL_UUID)))
        run(new.on_start(str(CALL_UUID)))
        run(old.on_end(None))
        self.assertIs(live.get(EXTENSION), new)
        run(new.on_end(None))
        self.assertEqual(live, {})


class PuttingTheTapBack(unittest.TestCase):
    def setUp(self):
        self.ari = Ari(password="secret")
        self.calls = []
        self.made = 0

        async def record(method, path, **params):
            self.calls.append((method, path))
            if method == "POST" and (path.endswith("/snoop") or path.endswith("/externalMedia")):
                self.made += 1
                return {"id": "chan-%d" % self.made, "state": "Up"}
            if method == "POST" and path == "/bridges":
                self.made += 1
                return {"id": "bridge-%d" % self.made}
            return {}

        self.ari._call = record

    def test_only_the_dead_taps_own_pieces_are_cleared_away(self):
        run(self.ari.tap("user-leg", EXTENSION))                 # chan-1, chan-2, bridge-3
        run(self.ari.observe_far_end(EXTENSION, "peer-leg"))     # chan-4, chan-5, bridge-6
        run(self.ari.speak_into(EXTENSION, "user-leg", "/tmp/x", "peer-leg"))  # chan-7
        self.calls.clear()

        self.assertTrue(run(self.ari.retap("user-leg", EXTENSION)))

        deleted = [path for method, path in self.calls if method == "DELETE"]
        self.assertEqual(
            sorted(deleted), ["/bridges/bridge-3", "/channels/chan-1", "/channels/chan-2"]
        )
        # The observer, the whisper and the new tap are all still to be hung
        # up when the call ends; none was forgotten.
        self.assertEqual(
            sorted(self.ari._channels[EXTENSION]),
            ["chan-4", "chan-5", "chan-7", "chan-8", "chan-9"],
        )
        self.assertEqual(sorted(self.ari._bridges[EXTENSION]), ["bridge-10", "bridge-6"])
        # And the whisper the far end hears typed speech through is the same one.
        self.assertEqual(self.ari._whisper[(EXTENSION, "peer")], "chan-7")

    def test_ending_the_call_still_hangs_everything_up(self):
        run(self.ari.tap("user-leg", EXTENSION))
        run(self.ari.retap("user-leg", EXTENSION))
        self.calls.clear()
        run(self.ari.release(EXTENSION))
        deleted = sorted(path for method, path in self.calls if method == "DELETE")
        self.assertEqual(deleted, ["/bridges/bridge-6", "/channels/chan-4", "/channels/chan-5"])
        self.assertEqual(self.ari._taps, {})


class FakeAri:
    def __init__(self):
        self.retapped = []

    async def tap(self, channel_id, extension):
        return True

    async def retap(self, channel_id, extension):
        self.retapped.append((channel_id, extension))
        return True

    async def release(self, extension):
        pass


class OnlyWhileTheCallIsUp(unittest.TestCase):
    def setUp(self):
        self.ari = FakeAri()
        self.watcher = CallWatcher(self.ari, {EXTENSION})

    def _event(self, name):
        run(self.watcher.on_ami_event({
            "event": name,
            "channel": "PJSIP/%s-0000001a" % EXTENSION,
            "uniqueid": "1789893148.112",
            "bridgeuniqueid": "bridge-7",
        }))

    def test_a_call_in_progress_is_tapped_again_on_its_own_channel(self):
        self._event("BridgeEnter")
        self.assertTrue(run(self.watcher.retap(EXTENSION)))
        self.assertEqual(self.ari.retapped, [("1789893148.112", EXTENSION)])

    def test_a_call_that_has_ended_is_left_alone(self):
        self._event("BridgeEnter")
        self._event("Hangup")
        self.assertFalse(run(self.watcher.retap(EXTENSION)))
        self.assertEqual(self.ari.retapped, [])


class SpeakingWithNoCaptionsStream(unittest.TestCase):
    def test_a_typed_reply_is_still_translated_and_played_into_the_call(self):
        played = []
        spoken = []

        async def play(extension, stem):
            played.append((extension, stem))
            return True

        class Hindi:
            def translate(self, text, source, target, spoken=False, timeout=6.0, voice=None):
                return "[%s>%s] %s" % (source, target, text)

        speech = FakeSpeech()

        async def wav_for(text, voice=None):
            spoken.append(text)
            return "/tmp/callcentral/abc"

        speech.wav_for = wav_for
        handler = CaptionHandler.for_speech_only(
            EXTENSION, their="hi", reading="en",
            speech=speech, play=play, translator=Hindi(),
        )
        self.assertTrue(run(handler.say("where are you", "warmFemale")))
        self.assertEqual(spoken, ["[en>hi] where are you"])
        self.assertEqual(played, [(EXTENSION, "/tmp/callcentral/abc")])


if __name__ == "__main__":
    unittest.main()
