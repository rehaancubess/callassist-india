"""Typed speech has to come out as frames a call can actually play."""
import asyncio, unittest
from audio_worker import protocol, resample
from audio_worker.control import ControlServer
from audio_worker.tts import Speech, VOICES


def run(c): return asyncio.get_event_loop().run_until_complete(c)


class Framing(unittest.TestCase):
    def test_synthesised_audio_is_cut_into_exact_call_frames(self):
        speech = Speech(api_key="test")
        # 1.5s of 24kHz PCM stands in for the API response.
        speech._synthesise = lambda text, voice: b"\x01\x00" * (24000 * 3 // 2)
        frames = run(speech.frames_for("hello"))
        self.assertTrue(frames)
        # Every frame must be exactly 320 bytes or Asterisk sees a bad packet.
        self.assertEqual({len(f) for f in frames}, {protocol.FRAME_BYTES})
        self.assertAlmostEqual(len(frames) * 20, 1500, delta=60)

    def test_a_ragged_tail_is_padded_not_truncated(self):
        speech = Speech(api_key="test")
        speech._synthesise = lambda text, voice: b"\x01\x00" * 5000  # not a round frame
        frames = run(speech.frames_for("hi"))
        self.assertEqual(len(frames[-1]), protocol.FRAME_BYTES)

    def test_nothing_is_spoken_without_a_key(self):
        self.assertEqual(run(Speech(api_key="").frames_for("hello")), [])

    def test_empty_text_is_not_sent_to_the_api(self):
        speech = Speech(api_key="test")
        speech._synthesise = lambda t, v: (_ for _ in ()).throw(AssertionError("called"))
        self.assertEqual(run(speech.frames_for("   ")), [])

    def test_app_voice_choices_map_to_real_voices(self):
        for choice in ("warmFemale", "warmMale", "neutral"):
            self.assertIn(choice, VOICES)


class Control(unittest.TestCase):
    def setUp(self):
        self.said = []
        async def speak(ext, text, voice=None):
            self.said.append((ext, text, voice)); return True
        self.server = ControlServer(speak)

    def post(self, body, path="/say"):
        return run(self.server._dispatch({"path": path, "body": body}))

    def test_routes_a_typed_sentence_to_the_right_call(self):
        status, payload = self.post('{"from":"8043513852","text":"I am at Gate 2."}')
        self.assertEqual(status, 200)
        self.assertTrue(payload["ok"])
        self.assertEqual(self.said, [("8043513852", "I am at Gate 2.", None)])

    def test_accepts_a_voice_choice(self):
        self.post('{"from":"8043513852","text":"hi","voice":"warmMale"}')
        self.assertEqual(self.said[0][2], "warmMale")

    def test_rejects_a_message_with_no_sender(self):
        status, _ = self.post('{"text":"hello"}')
        self.assertEqual(status, 400)
        self.assertEqual(self.said, [])

    def test_rejects_empty_text(self):
        status, _ = self.post('{"from":"8043513852","text":"   "}')
        self.assertEqual(status, 400)

    def test_ignores_unknown_paths(self):
        status, _ = self.post('{"from":"1","text":"x"}', path="/wat")
        self.assertEqual(status, 404)

    def test_reports_conflict_when_the_user_is_not_on_a_call(self):
        async def refuse(ext, text, voice=None): return False
        server = ControlServer(refuse)
        status, payload = run(server._dispatch(
            {"path": "/say", "body": '{"from":"8043513852","text":"hi"}'}))
        self.assertEqual(status, 409)
        self.assertFalse(payload["ok"])

    def test_survives_indic_text(self):
        self.post('{"from":"8043513852","text":"ನಾನು ಗೇಟ್ 2 ಬಳಿ ಇದ್ದೇನೆ"}')
        self.assertEqual(self.said[0][1], "ನಾನು ಗೇಟ್ 2 ಬಳಿ ಇದ್ದೇನೆ")


if __name__ == "__main__":
    unittest.main(verbosity=2)


class DiscardingOldSpeech(unittest.TestCase):
    """/tmp must not fill up over a long-running deployment."""

    def setUp(self):
        import tempfile
        self.dir = tempfile.mkdtemp()

    def _file(self, name, age_s):
        import os, time
        path = os.path.join(self.dir, name)
        with open(path, "wb") as f:
            f.write(b"x")
        os.utime(path, (time.time() - age_s, time.time() - age_s))
        return path

    def test_yesterdays_sentences_are_removed(self):
        import os
        from audio_worker.tts import _discard_old
        old = self._file("old.wav", 86400)
        _discard_old(self.dir)
        self.assertFalse(os.path.exists(old))

    def test_a_sentence_still_being_played_is_kept(self):
        import os
        from audio_worker.tts import _discard_old
        fresh = self._file("fresh.wav", 5)
        _discard_old(self.dir)
        self.assertTrue(os.path.exists(fresh))

    def test_a_missing_directory_is_not_an_error(self):
        from audio_worker.tts import _discard_old
        _discard_old(self.dir + "/nope")
