"""Where typed speech actually goes.

This is worth testing precisely because the failure is silent: audio was
synthesised perfectly and written into the tap, which is a copy of the call, so
nobody heard a word of it. Nothing errored. The tests below pin down the routing
rather than the synthesis.
"""

import asyncio
import unittest
from unittest import mock

from audio_worker.ari import Ari
from audio_worker.calls import CallWatcher
from audio_worker.server import CaptionHandler


# One loop for the whole module: CaptionHandler builds an asyncio.Queue in its
# constructor, which binds to whichever loop is current at the time.
# One loop for the module, left open on purpose: another suite runs a real
# server on it and closing it out from under that suite is not this module's
# business.
LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


class FakeSpeech:
    def __init__(self, stem="/tmp/callcentral/abc", frames=3):
        self.stem = stem
        self._frames = frames
        self.wavs = 0
        self.framed = 0

    async def wav_for(self, text, voice=None):
        self.wavs += 1
        return self.stem

    async def frames_for(self, text, voice=None):
        self.framed += 1
        return [b"\x00" * 320] * self._frames


class SpeakingOnARealCall(unittest.TestCase):
    """A tapped call: the speech must go into the bridge, not the tap."""

    def setUp(self):
        self.speech = FakeSpeech()
        self.played = []

    def _handler(self, accepts=True):
        async def play(extension, stem):
            self.played.append((extension, stem))
            return accepts

        handler = CaptionHandler(speech=self.speech, play=play)
        handler._extension = "8043513852"
        return handler

    def test_speech_is_played_into_the_call(self):
        handler = self._handler()
        self.assertTrue(run(handler.say("I am at Gate 2.")))
        self.assertEqual(self.played, [("8043513852", "/tmp/callcentral/abc")])

    def test_nothing_is_written_into_the_tap(self):
        # The regression: frames queued here are silently discarded.
        handler = self._handler()
        run(handler.say("I am at Gate 2."))
        self.assertTrue(handler._playback.empty())
        self.assertEqual(self.speech.framed, 0)

    def test_the_users_own_words_reach_the_transcript(self):
        handler = self._handler()
        run(handler.say("I am at Gate 2."))
        self.assertEqual(handler.lines, ["You: I am at Gate 2."])


class SpeakingWhenThereIsNoBridge(unittest.TestCase):
    """Extension 601 runs AudioSocket in the dialplan: frames are correct there."""

    def _handler(self):
        async def play(extension, stem):
            return False

        handler = CaptionHandler(speech=FakeSpeech(), play=play)
        handler._extension = "601"
        return handler

    def test_it_falls_back_to_writing_frames(self):
        handler = self._handler()
        self.assertTrue(run(handler.say("Hello.")))
        self.assertFalse(handler._playback.empty())

    def test_it_reports_failure_when_there_is_no_audio_at_all(self):
        speech = FakeSpeech(stem=None, frames=0)

        async def play(extension, stem):
            return False

        handler = CaptionHandler(speech=speech, play=play)
        self.assertFalse(run(handler.say("Hello.")))

    def test_a_silent_failure_is_never_reported_as_spoken(self):
        # The app tells the user "Spoken aloud"; it must be true.
        speech = FakeSpeech(stem=None, frames=0)
        handler = CaptionHandler(speech=speech, play=None)
        self.assertFalse(run(handler.say("Hello.")))
        self.assertEqual(handler.lines, [])


class RejectedTranscriber:
    """Behaves like a revoked API key: the socket opens, then the send fails."""

    closed = 0

    def __init__(self, **kwargs):
        pass

    async def start(self):
        raise ConnectionError("invalid_api_key")

    async def close(self):
        RejectedTranscriber.closed += 1


CALL_ID = "00000000-0000-0000-0000-008043513852"


def settle(seconds=0.05):
    run(asyncio.sleep(seconds))


class FakeAmi:
    def __init__(self):
        self.sent = []

    async def send_caption(self, extension, payload):
        self.sent.append(payload)
        return True


class FlakyTranscriber:
    """Fails the first [failures] connection attempts, then works."""

    failures = 0
    attempts = 0
    instances = []

    def __init__(self, **kwargs):
        self.connected = False
        self.fed = []
        self.closed = False
        FlakyTranscriber.instances.append(self)

    @property
    def configured(self):
        return True

    async def start(self):
        FlakyTranscriber.attempts += 1
        if FlakyTranscriber.attempts <= FlakyTranscriber.failures:
            raise ConnectionResetError("Connection reset by peer")
        self.connected = True
        return True

    async def feed(self, pcm):
        self.fed.append(pcm)

    async def close(self):
        self.closed = True
        self.connected = False


def flaky(failures):
    FlakyTranscriber.failures = failures
    FlakyTranscriber.attempts = 0
    FlakyTranscriber.instances = []
    return mock.patch("audio_worker.server.Transcriber", FlakyTranscriber)


def quick(handler):
    handler.RETRY_DELAYS = (0.01,)
    handler.CHECK_SECONDS = 0.01
    return handler


class CaptionsFailingDoesNotEndTheCall(unittest.TestCase):
    """A dead key once unregistered the call, so typed replies failed too."""

    def test_the_call_stays_registered_for_typed_speech(self):
        live = {}
        handler = quick(CaptionHandler(registry=live, speech=FakeSpeech(), play=None))
        with mock.patch("audio_worker.server.Transcriber", RejectedTranscriber):
            run(handler.on_start(CALL_ID))
            settle()
            self.assertIs(live.get("8043513852"), handler)
            self.assertTrue(run(handler.say("Hello.")))
            run(handler.on_end(None))

    def test_the_failed_stream_is_closed(self):
        RejectedTranscriber.closed = 0
        handler = quick(CaptionHandler(registry={}, speech=FakeSpeech(), play=None))
        with mock.patch("audio_worker.server.Transcriber", RejectedTranscriber):
            run(handler.on_start(CALL_ID))
            settle()
            run(handler.on_end(None))
        self.assertGreaterEqual(RejectedTranscriber.closed, 1)
        self.assertIsNone(handler._stt)


class TheCaptionLinkNeverGoesQuiet(unittest.TestCase):
    """Asterisk killed a tap whose socket had nothing to read at the moment it
    looked ("Failed to read header from AudioSocket: Resource temporarily
    unavailable"), leaving the call with no captions and no typed speech."""

    def test_an_idle_tap_sends_silence(self):
        handler = CaptionHandler(registry={}, speech=FakeSpeech(), play=None)
        frame = run(handler.next_playback())
        self.assertEqual(frame, b"\x00" * 320)

    def test_the_far_end_observer_sends_silence_too(self):
        from audio_worker.server import AudioLevelHandler

        self.assertEqual(run(AudioLevelHandler().next_playback()), b"\x00" * 320)

    def test_queued_audio_goes_first(self):
        handler = CaptionHandler(registry={}, speech=FakeSpeech(), play=None)
        handler._playback.put_nowait(b"\x01" * 320)
        self.assertEqual(run(handler.next_playback()), b"\x01" * 320)
        self.assertEqual(run(handler.next_playback()), b"\x00" * 320)


class CaptionsInTheReadersLanguage(unittest.TestCase):
    """Left to guess, the transcriber turned faint English into other languages.

    The line's user reads in one language; captions are transcribed in it.
    """

    class Recording(FlakyTranscriber):
        languages = []

        def __init__(self, **kwargs):
            super().__init__(**kwargs)
            type(self).languages.append(kwargs.get("language"))

    def setUp(self):
        FlakyTranscriber.failures = 0
        FlakyTranscriber.attempts = 0
        self.Recording.languages = []

    def _start(self, language_for):
        handler = quick(CaptionHandler(
            registry={}, speech=FakeSpeech(), play=None, language_for=language_for,
        ))
        with mock.patch("audio_worker.server.Transcriber", self.Recording):
            run(handler.on_start(CALL_ID))
            settle(0.2)
            started = handler._stt is not None and handler._stt.connected
            run(handler.on_end(None))
        return started

    def test_captions_use_the_users_reading_language(self):
        asked = []
        started = self._start(lambda ext: asked.append(ext) or "en")
        self.assertTrue(started)
        self.assertEqual(asked, ["8043513852"])
        self.assertEqual(self.Recording.languages, ["en"])

    def test_a_failed_lookup_still_captions_the_call(self):
        def broken(ext):
            raise RuntimeError("Firestore unavailable")

        self.assertTrue(self._start(broken))
        self.assertEqual(self.Recording.languages, [None])

    def test_no_saved_language_leaves_detection_on(self):
        self.assertTrue(self._start(lambda ext: None))
        self.assertEqual(self.Recording.languages, [None])


class CaptionsRecover(unittest.TestCase):
    """One connection reset used to cost a whole call its captions."""

    def test_starting_does_not_hold_up_the_call_audio(self):
        class HangingTranscriber(FlakyTranscriber):
            async def start(self):
                await asyncio.sleep(3600)  # OpenAI not answering

        handler = quick(CaptionHandler(registry={}, speech=FakeSpeech(), play=None))
        with mock.patch("audio_worker.server.Transcriber", HangingTranscriber):
            # on_start runs inside the loop that reads call audio; it must
            # return while the connection attempt is still hanging.
            run(asyncio.wait_for(handler.on_start(CALL_ID), 1))
            run(asyncio.wait_for(handler.on_audio(b"frame"), 1))
            run(handler.on_end(None))

    def test_a_failed_first_attempt_is_retried(self):
        ami = FakeAmi()
        handler = quick(CaptionHandler(ami=ami, registry={}, speech=FakeSpeech(), play=None))
        with flaky(1):
            run(handler.on_start(CALL_ID))
            settle(0.2)
            self.assertIsNotNone(handler._stt)
            self.assertTrue(handler._stt.connected)
            run(handler.on_end(None))
        self.assertEqual(FlakyTranscriber.attempts, 2)
        # The phone was told, then told it was back.
        self.assertEqual(
            [m["state"] for m in ami.sent], ["reconnecting", "live"]
        )

    def test_what_was_said_while_connecting_still_becomes_captions(self):
        handler = quick(CaptionHandler(registry={}, speech=FakeSpeech(), play=None))
        with flaky(1):
            run(handler.on_start(CALL_ID))
            run(handler.on_audio(b"first words"))
            settle(0.2)
            run(handler.on_audio(b"later"))
            fed = handler._stt.fed
            run(handler.on_end(None))
        self.assertEqual(fed, [b"first words", b"later"])

    def test_a_stream_that_drops_mid_call_reconnects(self):
        ami = FakeAmi()
        handler = quick(CaptionHandler(ami=ami, registry={}, speech=FakeSpeech(), play=None))
        with flaky(0):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            first = handler._stt
            first.connected = False  # OpenAI closed it
            settle(0.2)
            second = handler._stt
            run(handler.on_end(None))
        self.assertIsNot(first, second)
        self.assertTrue(first.closed)
        self.assertEqual([m["state"] for m in ami.sent], ["reconnecting", "live"])

    def test_repeated_failures_say_unavailable_and_keep_trying(self):
        ami = FakeAmi()
        handler = quick(CaptionHandler(ami=ami, registry={}, speech=FakeSpeech(), play=None))
        with flaky(1000):
            run(handler.on_start(CALL_ID))
            settle(0.3)
            attempts = FlakyTranscriber.attempts
            run(handler.on_end(None))
        self.assertGreater(attempts, CaptionHandler.UNAVAILABLE_AFTER)
        self.assertEqual([m["state"] for m in ami.sent], ["reconnecting", "unavailable"])

    def test_a_call_whose_captions_just_work_sends_no_status(self):
        ami = FakeAmi()
        handler = quick(CaptionHandler(ami=ami, registry={}, speech=FakeSpeech(), play=None))
        with flaky(0):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler.on_end(None))
        self.assertEqual(ami.sent, [])

    def test_ending_the_call_stops_retrying(self):
        handler = quick(CaptionHandler(registry={}, speech=FakeSpeech(), play=None))
        with flaky(1000):
            run(handler.on_start(CALL_ID))
            settle(0.05)
            run(handler.on_end(None))
            before = FlakyTranscriber.attempts
            settle(0.1)
        self.assertEqual(FlakyTranscriber.attempts, before)


class FakeAri:
    def __init__(self):
        self.tapped = []
        self.released = []

    async def tap(self, channel_id, extension):
        self.tapped.append((channel_id, extension))
        return True

    async def release(self, extension):
        self.released.append(extension)


class TapsAreCleanedUp(unittest.TestCase):
    """Snoop channels outlive the call that made them unless we hang them up."""

    def setUp(self):
        self.ari = FakeAri()
        self.watcher = CallWatcher(self.ari, {"8043513852"})

    def _enter(self, uniqueid="1724400000.42", channel="PJSIP/8043513852-0000001a"):
        run(
            self.watcher.on_ami_event(
                {
                    "event": "BridgeEnter",
                    "channel": channel,
                    "uniqueid": uniqueid,
                    "bridgeuniqueid": "bridge-7",
                }
            )
        )

    def test_the_call_is_tapped_when_it_connects(self):
        self._enter()
        self.assertEqual(self.ari.tapped, [("1724400000.42", "8043513852")])

    def test_the_tap_is_released_when_the_call_ends(self):
        self._enter()
        run(self.watcher.on_ami_event({"event": "Hangup", "uniqueid": "1724400000.42"}))
        self.assertEqual(self.ari.released, ["8043513852"])

    def test_a_call_is_tapped_only_once(self):
        self._enter()
        self._enter()
        self.assertEqual(len(self.ari.tapped), 1)

    def test_other_projects_on_this_pbx_are_left_alone(self):
        self._enter(uniqueid="1724400000.99", channel="PJSIP/8035221111-0000001a")
        self.assertEqual(self.ari.tapped, [])


class FindingBothSidesOfTheCall(unittest.TestCase):
    """Both legs have to be found: each one gets its own whisper."""

    USER = "PJSIP/8043513852-0000001a"
    USER_ID = "1724400000.42"

    def setUp(self):
        self.ari = FakeAri()
        self.watcher = CallWatcher(self.ari, {"8043513852"})

    def _enter(self, channel, uniqueid, bridge="bridge-7"):
        run(
            self.watcher.on_ami_event(
                {
                    "event": "BridgeEnter",
                    "channel": channel,
                    "uniqueid": uniqueid,
                    "bridgeuniqueid": bridge,
                }
            )
        )

    def test_the_users_own_channel_is_what_speech_is_whispered_into(self):
        self._enter(self.USER, self.USER_ID)
        self.assertEqual(self.watcher.own["8043513852"], self.USER_ID)

    def test_the_users_own_channel_is_forgotten_when_the_call_ends(self):
        self._enter(self.USER, self.USER_ID)
        run(self.watcher.on_ami_event({"event": "Hangup", "uniqueid": self.USER_ID}))
        self.assertEqual(self.watcher.own, {})

    def test_the_far_end_is_found_when_it_joins_after_the_user(self):
        self._enter(self.USER, self.USER_ID)
        self._enter("PJSIP/airtel-0000001b", "1724400000.43")
        self.assertEqual(self.watcher.peers["8043513852"], "1724400000.43")

    def test_the_far_end_is_found_when_it_joined_first(self):
        # An incoming call: the trunk's channel is in the bridge before ours.
        self._enter("PJSIP/airtel-0000001b", "1724400000.43")
        self._enter(self.USER, self.USER_ID)
        self.assertEqual(self.watcher.peers["8043513852"], "1724400000.43")

    def test_the_user_is_never_their_own_far_end(self):
        self._enter(self.USER, self.USER_ID)
        self.assertNotIn("8043513852", self.watcher.peers)

    def test_a_call_in_another_bridge_is_not_mistaken_for_the_far_end(self):
        self._enter(self.USER, self.USER_ID)
        self._enter("PJSIP/8035221111-0000009z", "1724400000.99", bridge="bridge-9")
        self.assertNotIn("8043513852", self.watcher.peers)

    def test_the_far_end_is_forgotten_when_the_call_ends(self):
        self._enter(self.USER, self.USER_ID)
        self._enter("PJSIP/airtel-0000001b", "1724400000.43")
        run(self.watcher.on_ami_event({"event": "Hangup", "uniqueid": self.USER_ID}))
        self.assertEqual(self.watcher.peers, {})

    def test_a_transfer_moves_the_far_end_to_whoever_is_there_now(self):
        self._enter(self.USER, self.USER_ID)
        self._enter("PJSIP/airtel-0000001b", "1724400000.43")
        run(
            self.watcher.on_ami_event(
                {
                    "event": "BridgeLeave",
                    "uniqueid": "1724400000.43",
                    "bridgeuniqueid": "bridge-7",
                }
            )
        )
        self._enter("PJSIP/airtel-0000001c", "1724400000.44")
        self.assertEqual(self.watcher.peers["8043513852"], "1724400000.44")


class WhichLegHearsTheSentence(unittest.TestCase):
    """Only the person being called hears it, and only via their own leg.

    Two separate findings, both measured on real calls on 2026-09-14. A
    whisper is mixed into frames already travelling that way, so it reaches
    the handset the audio is heading towards and no other — whispering into
    the user's own leg put the sentence in the user's ear and left the far
    end at peak 0.000. And the user should not hear it at all: they typed it
    and can read it on screen, so playing it back only confused matters.
    """

    OWN = "1724400000.42"
    PEER = "1724400000.43"

    def setUp(self):
        self.ari = Ari(password="secret")
        self.calls = []

        async def record(method, path, **params):
            self.calls.append((method, path, params))
            if path.endswith("/snoop"):
                return {"id": "snoop-for-" + path.split("/")[2], "state": "Up"}
            return {}

        self.ari._call = record

    def _snooped(self):
        return [p.split("/")[2] for _, p, _ in self.calls if p.endswith("/snoop")]

    def _played_into(self):
        return [p.split("/")[2] for _, p, _ in self.calls if p.endswith("/play")]

    def test_the_far_end_is_the_leg_that_is_whispered_into(self):
        self.assertTrue(
            run(self.ari.speak_into("8043513852", self.OWN, "/tmp/x", self.PEER))
        )
        self.assertEqual(self._snooped(), [self.PEER])
        self.assertEqual(self._played_into(), ["snoop-for-" + self.PEER])

    def test_the_users_own_leg_is_never_played_into(self):
        run(self.ari.speak_into("8043513852", self.OWN, "/tmp/x", self.PEER))
        self.assertNotIn(self.OWN, self._snooped())
        self.assertNotIn("snoop-for-" + self.OWN, self._played_into())

    def test_the_whisper_is_the_write_direction(self):
        run(self.ari.speak_into("8043513852", self.OWN, "/tmp/x", self.PEER))
        directions = [
            params["whisper"] for _, path, params in self.calls
            if path.endswith("/snoop")
        ]
        self.assertEqual(directions, ["out"])

    def test_one_snoop_is_reused_for_the_next_sentence(self):
        run(self.ari.speak_into("8043513852", self.OWN, "/tmp/a", self.PEER))
        run(self.ari.speak_into("8043513852", self.OWN, "/tmp/b", self.PEER))
        self.assertEqual(self._snooped(), [self.PEER])
        self.assertEqual(len(self._played_into()), 2)

    def test_nothing_is_spoken_when_the_far_end_is_unknown(self):
        # Better silence than the sentence landing in the wrong ear.
        self.assertFalse(run(self.ari.speak_into("8043513852", self.OWN, "/tmp/x")))
        self.assertEqual(self._snooped(), [])

    def test_ending_the_call_forgets_the_whisper(self):
        run(self.ari.speak_into("8043513852", self.OWN, "/tmp/x", self.PEER))
        run(self.ari.release("8043513852"))
        self.assertEqual(self.ari._whisper, {})


if __name__ == "__main__":
    unittest.main()
