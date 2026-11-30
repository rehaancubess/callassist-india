"""Suggested replies: three short, safe replies after each thing they say."""

import asyncio
import io
import json
import threading
import unittest
from unittest import mock

from audio_worker.server import CaptionHandler
from audio_worker.suggest import INSTRUCTIONS, Suggester, clean
from test_speaking import CALL_ID, FakeAmi, FakeSpeech, flaky, quick, run, settle


class WhatReachesThePhone(unittest.TestCase):
    def test_at_most_three_distinct_short_replies(self):
        self.assertEqual(
            clean(["  One moment  ", "one moment", "", "x" * 61, "Yes please", "No", "Extra"]),
            ["One moment", "Yes please", "No"],
        )

    def test_anything_but_a_list_is_nothing(self):
        self.assertEqual(clean(None), [])
        self.assertEqual(clean("One moment"), [])


class AskingTheModel(unittest.TestCase):
    def _reply(self, content):
        body = json.dumps({"choices": [{"message": {"content": content}}]}).encode()
        return mock.MagicMock(__enter__=lambda s: io.BytesIO(body), __exit__=lambda *a: False)

    def test_the_conversation_is_labelled_and_replies_come_back(self):
        sent = {}

        def fake_urlopen(req, timeout):
            sent.update(json.loads(req.data))
            return self._reply(json.dumps({"replies": ["Please wait", "Coming now", "Thanks"]}))

        with mock.patch("audio_worker.suggest.urllib.request.urlopen", fake_urlopen):
            replies = Suggester(api_key="k").suggest(["Which floor?", "You: Okay"])
        self.assertEqual(replies, ["Please wait", "Coming now", "Thanks"])
        self.assertEqual(sent["messages"][1]["content"], "Them: Which floor?\nYou: Okay")
        self.assertEqual(sent["reasoning_effort"], "none")

    def test_on_a_translated_call_they_are_written_in_the_users_language(self):
        # They used to be in the other person's, which the user cannot read.
        sent = {}

        def fake_urlopen(req, timeout):
            sent.update(json.loads(req.data))
            return self._reply(json.dumps({"replies": ["Coming now"]}))

        with mock.patch("audio_worker.suggest.urllib.request.urlopen", fake_urlopen):
            Suggester(api_key="k").suggest(["Where are you?"], "English")
        instructions = sent["messages"][0]["content"]
        self.assertIn("Write in English.", instructions)
        self.assertNotIn("the language the other person is speaking", instructions)

    def test_it_is_told_not_to_invent_the_users_details(self):
        # Tried against the model: asked "Which floor?", it answered
        # "Third floor, please" for a user whose floor it cannot know.
        self.assertIn("floor", INSTRUCTIONS)
        self.assertIn("Never state facts about the user", INSTRUCTIONS)

    def test_a_failure_means_no_suggestions_not_an_error(self):
        with mock.patch(
            "audio_worker.suggest.urllib.request.urlopen", side_effect=OSError("timed out")
        ):
            self.assertEqual(Suggester(api_key="k").suggest(["Hello?"]), [])

    def test_without_a_key_it_asks_nothing(self):
        with mock.patch("audio_worker.suggest.urllib.request.urlopen") as urlopen:
            self.assertEqual(Suggester(api_key="").suggest(["Hello?"]), [])
        urlopen.assert_not_called()


class DuringACall(unittest.TestCase):
    def _handler(self, suggester, ami):
        return quick(CaptionHandler(
            ami=ami, registry={}, speech=FakeSpeech(), play=None, suggester=suggester,
        ))

    def test_what_they_say_brings_fresh_suggestions(self):
        class Quick:
            def suggest(self, lines):
                return ["One moment please", "Coming now", "Thank you"]

        ami = FakeAmi()
        handler = self._handler(Quick(), ami)
        with flaky(0):
            run(handler.on_start(CALL_ID))
            run(handler._on_final("Which floor should I come to?"))
            settle(0.2)
            run(handler.on_end(None))
        self.assertIn(
            {"type": "suggestions", "items": ["One moment please", "Coming now", "Thank you"]},
            ami.sent,
        )

    def test_only_the_newest_suggestions_are_sent(self):
        release = threading.Event()

        class SlowFirst:
            calls = 0

            def suggest(self, lines):
                SlowFirst.calls += 1
                if SlowFirst.calls == 1:
                    release.wait(2)
                    return ["Stale reply"]
                return ["Fresh reply"]

        ami = FakeAmi()
        handler = self._handler(SlowFirst(), ami)
        with flaky(0):
            run(handler.on_start(CALL_ID))
            run(handler._on_final("Hello?"))
            settle(0.05)
            run(handler._on_final("Which floor?"))
            settle(0.1)
            release.set()
            settle(0.2)
            run(handler.on_end(None))
        items = [m["items"] for m in ami.sent if m.get("type") == "suggestions"]
        self.assertEqual(items, [["Fresh reply"]])


if __name__ == "__main__":
    unittest.main()
