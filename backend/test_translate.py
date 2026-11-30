"""Translated calls: they speak one language, the user reads another."""

import io
import json
import unittest
from unittest import mock

from audio_worker.control import ControlServer
from audio_worker.server import CaptionHandler
from audio_worker.translate import READING, SPEAKING, Translator, WaitingLanguages, same
from test_speaking import CALL_ID, FakeAmi, FakeSpeech, FlakyTranscriber, flaky, quick, run, settle


class AskingTheModel(unittest.TestCase):
    def _reply(self, content):
        body = json.dumps({"choices": [{"message": {"content": content}}]}).encode()
        return mock.MagicMock(__enter__=lambda s: io.BytesIO(body), __exit__=lambda *a: False)

    def _translate(self, *args, **kwargs):
        sent = {}

        def fake_urlopen(req, timeout):
            sent.update(json.loads(req.data), timeout=timeout)
            return self._reply(json.dumps({"translation": "  Where are  you? "}))

        with mock.patch("audio_worker.translate.urllib.request.urlopen", fake_urlopen):
            return Translator(api_key="k").translate(*args, **kwargs), sent

    def test_a_caption_comes_back_in_the_readers_language(self):
        translated, sent = self._translate("आप कहाँ हो?", "hi", "en")
        self.assertEqual(translated, "Where are you?")
        self.assertEqual(sent["messages"][1]["content"], "आप कहाँ हो?")
        self.assertEqual(sent["reasoning_effort"], "none")

    def test_the_model_is_given_names_not_codes(self):
        # "or" and "as" are language codes and English words.
        _, sent = self._translate("ନମସ୍କାର", "or", "as")
        self.assertIn("Odia", sent["messages"][0]["content"])
        self.assertIn("Assamese", sent["messages"][0]["content"])

    def test_a_reply_is_written_to_be_said_aloud(self):
        _, sent = self._translate("I'm at Gate 2", "en", "hi", True, 4.0)
        self.assertIn("spoken aloud", sent["messages"][0]["content"])
        self.assertEqual(sent["timeout"], 4.0)

    def test_a_reply_takes_the_grammar_of_the_voice_that_says_it(self):
        # Seen on the PBX: "I'm coming downstairs" came back as "aa raha hoon",
        # a man's verb, for a user whose voice on the call is a woman's.
        _, sent = self._translate("I'm coming downstairs", "en", "hi", True, 4.0, "warmFemale")
        self.assertIn("a woman's voice", sent["messages"][0]["content"])
        _, sent = self._translate("I'm coming downstairs", "en", "hi", True, 4.0, "neutral")
        self.assertNotIn("voice. Where", sent["messages"][0]["content"])

    def test_a_caption_is_not_told_about_any_voice(self):
        _, sent = self._translate("आप कहाँ हो?", "hi", "en", False, 6.0, "warmFemale")
        self.assertNotIn("voice. Where", sent["messages"][0]["content"])

    def test_it_is_told_to_translate_what_was_said_not_to_answer_it(self):
        # The other person's words are a stranger's input to a model.
        self.assertIn("Never answer it", READING)
        self.assertIn("Never answer it", SPEAKING)

    def test_one_language_needs_no_translating(self):
        with mock.patch("audio_worker.translate.urllib.request.urlopen") as urlopen:
            self.assertIsNone(Translator(api_key="k").translate("Hello", "en", "en-IN"))
        urlopen.assert_not_called()

    def test_a_failure_means_no_translation_not_an_error(self):
        with mock.patch(
            "audio_worker.translate.urllib.request.urlopen", side_effect=OSError("timed out")
        ):
            self.assertIsNone(Translator(api_key="k").translate("नमस्ते", "hi", "en"))

    def test_without_a_key_it_asks_nothing(self):
        with mock.patch("audio_worker.translate.urllib.request.urlopen") as urlopen:
            self.assertIsNone(Translator(api_key="").translate("नमस्ते", "hi", "en"))
        urlopen.assert_not_called()

    def test_two_unknown_languages_are_not_the_same_language(self):
        self.assertFalse(same(None, ""))
        self.assertTrue(same("HI", "hi-IN"))


class NamedBeforeTheCallConnects(unittest.TestCase):
    def test_what_the_phone_said_is_handed_over_once(self):
        waiting = WaitingLanguages()
        waiting.note("8043513854", "hi", "en")
        self.assertEqual(waiting.take("8043513854"), {"their": "hi", "reading": "en"})
        self.assertIsNone(waiting.take("8043513854"))

    def test_a_note_for_a_call_that_never_connected_is_not_kept(self):
        now = [1000.0]
        waiting = WaitingLanguages(clock=lambda: now[0])
        waiting.note("8043513854", "hi", "en")
        now[0] += WaitingLanguages.KEEP_SECONDS + 1
        self.assertIsNone(waiting.take("8043513854"))

    def test_nothing_is_noted_without_a_language(self):
        waiting = WaitingLanguages()
        waiting.note("8043513854", "")
        self.assertIsNone(waiting.take("8043513854"))


class FakeTranslator:
    """Hindi in, English out, and the reverse for what the user types."""

    def __init__(self, fails=False):
        self.fails = fails
        self.asked = []
        self.voices = []

    def translate(self, text, source, target, spoken=False, timeout=6.0, voice=None):
        self.voices.append(voice)
        self.asked.append((text, source, target, spoken))
        if self.fails:
            return None
        return "[{}>{}] {}".format(source, target, text)


class Recording(FlakyTranscriber):
    languages = []

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        Recording.languages.append(kwargs.get("language"))


class DuringATranslatedCall(unittest.TestCase):
    def setUp(self):
        FlakyTranscriber.failures = 0
        FlakyTranscriber.attempts = 0
        FlakyTranscriber.instances = []
        Recording.languages = []
        self.ami = FakeAmi()
        self.speech = FakeSpeech()
        self.spoken = []

        async def wav_for(text, voice=None):
            self.spoken.append(text)
            return "/tmp/callcentral/abc"

        self.speech.wav_for = wav_for

    def _handler(self, translator, waiting=None, suggester=None, reading="en"):
        async def play(extension, stem):
            return True

        return quick(CaptionHandler(
            ami=self.ami,
            registry={},
            speech=self.speech,
            play=play,
            language_for=lambda ext: reading,
            suggester=suggester,
            translator=translator,
            their_language_for=(lambda ext: waiting) if waiting else None,
        ))

    def _captions(self):
        return [m for m in self.ami.sent if m.get("type") == "caption"]

    def test_what_they_say_is_read_in_the_users_language(self):
        translator = FakeTranslator()
        handler = self._handler(translator, {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_final("आप कहाँ हो?"))
            run(handler.on_end(None))
        self.assertEqual(
            self._captions(),
            [{"type": "caption", "kind": "final", "text": "[hi>en] आप कहाँ हो?", "src": "hi"}],
        )

    def test_the_call_is_listened_to_in_their_language(self):
        handler = self._handler(FakeTranslator(), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler.on_end(None))
        self.assertEqual(Recording.languages, ["hi"])

    def test_the_words_as_spoken_are_never_sent_to_the_phone(self):
        handler = self._handler(FakeTranslator(), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_partial("आप"))
            run(handler._on_partial("आप कहाँ"))
            run(handler._on_final("आप कहाँ हो?"))
            run(handler._on_partial("मैं"))
            run(handler.on_end(None))
        # One "someone is speaking" per turn, then the sentence.
        self.assertEqual(
            [(m["kind"], m["text"]) for m in self._captions()],
            [
                ("partial", CaptionHandler.SPEAKING),
                ("final", "[hi>en] आप कहाँ हो?"),
                ("partial", CaptionHandler.SPEAKING),
            ],
        )

    def test_two_people_with_one_language_are_left_alone(self):
        translator = FakeTranslator()
        handler = self._handler(translator, {"their": "en", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_partial("Where are"))
            run(handler._on_final("Where are you?"))
            self.assertTrue(run(handler.say("Gate 2.")))
            run(handler.on_end(None))
        self.assertEqual(translator.asked, [])
        self.assertEqual(
            self._captions(),
            [
                {"type": "caption", "kind": "partial", "text": "Where are"},
                {"type": "caption", "kind": "final", "text": "Where are you?"},
            ],
        )
        self.assertEqual(self.spoken, ["Gate 2."])

    def test_a_caption_that_cannot_be_translated_is_still_a_caption(self):
        handler = self._handler(FakeTranslator(fails=True), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_final("आप कहाँ हो?"))
            run(handler.on_end(None))
        self.assertEqual(
            self._captions(), [{"type": "caption", "kind": "final", "text": "आप कहाँ हो?"}]
        )

    def test_a_typed_reply_is_spoken_in_their_language(self):
        translator = FakeTranslator()
        handler = self._handler(translator, {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            self.assertTrue(run(handler.say("Gate 2. Blue building.", "warmFemale")))
            lines = list(handler.lines)
            run(handler.on_end(None))
        self.assertEqual(self.spoken, ["[en>hi] Gate 2. Blue building."])
        self.assertEqual(translator.asked, [("Gate 2. Blue building.", "en", "hi", True)])
        self.assertEqual(translator.voices, ["warmFemale"])
        # The transcript keeps what the user typed, which is what they saw.
        self.assertEqual(lines, ["You: Gate 2. Blue building."])

    def test_a_reply_that_cannot_be_translated_is_spoken_as_typed(self):
        handler = self._handler(FakeTranslator(fails=True), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            self.assertTrue(run(handler.say("Gate 2.")))
            run(handler.on_end(None))
        self.assertEqual(self.spoken, ["Gate 2."])

    def test_a_reply_that_outran_the_language_still_names_it(self):
        # No note was waiting: the message naming the language was lost.
        handler = self._handler(FakeTranslator())
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            self.assertTrue(run(handler.say("Gate 2.", None, "hi")))
            settle(0.1)
            run(handler.on_end(None))
        self.assertEqual(self.spoken, ["[en>hi] Gate 2."])
        self.assertEqual(Recording.languages, ["en", "hi"])

    def test_changing_their_language_mid_call_listens_in_the_new_one(self):
        handler = self._handler(FakeTranslator(), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            first = handler._stt
            run(handler.set_languages("kn"))
            settle(0.1)
            run(handler._on_final("ನೀವು ಎಲ್ಲಿದ್ದೀರಿ?"))
            second = handler._stt
            run(handler.on_end(None))
        self.assertTrue(first.closed)
        self.assertIsNot(first, second)
        self.assertEqual(Recording.languages, ["hi", "kn"])
        self.assertEqual(self._captions()[-1]["src"], "kn")
        # Nothing failed, so the phone is not told captions did.
        self.assertEqual([m for m in self.ami.sent if m.get("type") == "caption_status"], [])

    def test_naming_the_same_language_again_changes_nothing(self):
        handler = self._handler(FakeTranslator(), {"their": "hi", "reading": "en"})
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            first = handler._stt
            run(handler.set_languages("hi", "en"))
            settle(0.05)
            same_stream = handler._stt is first
            run(handler.on_end(None))
        self.assertTrue(same_stream)
        self.assertEqual(Recording.languages, ["hi"])

    def test_suggested_replies_are_written_for_the_user_to_read(self):
        class Noting:
            asked = []

            def suggest(self, lines, language=None):
                Noting.asked.append((list(lines), language))
                return ["Coming now"]

        handler = self._handler(
            FakeTranslator(), {"their": "hi", "reading": "en"}, suggester=Noting()
        )
        with mock.patch("audio_worker.server.Transcriber", Recording):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_final("आप कहाँ हो?"))
            settle(0.2)
            run(handler.on_end(None))
        self.assertEqual(Noting.asked, [(["[hi>en] आप कहाँ हो?"], "English")])
        self.assertIn({"type": "suggestions", "items": ["Coming now"]}, self.ami.sent)

    def test_without_a_translator_the_call_is_captioned_as_before(self):
        handler = self._handler(None, {"their": "hi", "reading": "en"})
        with flaky(0):
            run(handler.on_start(CALL_ID))
            settle(0.1)
            run(handler._on_final("आप कहाँ हो?"))
            self.assertTrue(run(handler.say("Gate 2.")))
            run(handler.on_end(None))
        self.assertEqual(
            self._captions(), [{"type": "caption", "kind": "final", "text": "आप कहाँ हो?"}]
        )
        self.assertEqual(self.spoken, ["Gate 2."])


class WhatThePhoneSends(unittest.TestCase):
    def setUp(self):
        self.named = []
        self.spoken = []

        async def speak(extension, text, voice=None, to=None):
            self.spoken.append((extension, text, voice, to))
            return True

        async def set_languages(extension, their, reading=None):
            self.named.append((extension, their, reading))

        self.server = ControlServer(speak, set_languages=set_languages)

    def _send(self, payload, server=None):
        return run((server or self.server)._dispatch(
            {"method": "POST", "path": "/say", "body": json.dumps(payload)}
        ))

    def test_the_languages_on_a_call_are_passed_on(self):
        status, _ = self._send(
            {"type": "language", "from": "8043513854", "their": "hi", "reading": "en"}
        )
        self.assertEqual(status, 200)
        self.assertEqual(self.named, [("8043513854", "hi", "en")])
        self.assertEqual(self.spoken, [])

    def test_naming_no_language_is_refused(self):
        status, _ = self._send({"type": "language", "from": "8043513854"})
        self.assertEqual(status, 400)
        self.assertEqual(self.named, [])

    def test_a_reply_carries_their_language(self):
        status, _ = self._send(
            {"type": "say", "from": "8043513854", "text": "Gate 2.", "to": "hi"}
        )
        self.assertEqual(status, 200)
        self.assertEqual(self.spoken, [("8043513854", "Gate 2.", None, "hi")])

    def test_a_reply_from_an_older_app_is_spoken_as_it_always_was(self):
        heard = []

        async def speak(extension, text, voice=None):
            heard.append((extension, text, voice))
            return True

        status, _ = self._send(
            {"type": "say", "from": "8043513854", "text": "Gate 2."}, ControlServer(speak)
        )
        self.assertEqual(status, 200)
        self.assertEqual(heard, [("8043513854", "Gate 2.", None)])


if __name__ == "__main__":
    unittest.main()
