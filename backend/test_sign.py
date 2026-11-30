"""Reading Indian Sign Language into a sentence.

The behaviour worth pinning is what happens when things go wrong: the user is
mid-call, has signed something, and needs to end up with words they can send
whatever the network or the model did.
"""

import asyncio
import json
import unittest

from audio_worker.control import ControlServer
from audio_worker.sign import SignReader

LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


class WhenTheModelIsUnreachable(unittest.TestCase):
    """Losing grammar is survivable. Losing the sentence is not."""

    def setUp(self):
        self.reader = SignReader(api_key="")

    def test_the_signed_words_come_back_as_they_were(self):
        self.assertEqual(
            run(self.reader.sentence_for(["I", "WAIT", "GATE", "TWO"])),
            "I WAIT GATE TWO",
        )

    def test_a_failed_call_still_returns_the_words(self):
        reader = SignReader(api_key="not-a-key")
        reader._ask = lambda gloss, language: (_ for _ in ()).throw(OSError("down"))
        self.assertEqual(run(reader.sentence_for(["HELP", "NOW"])), "HELP NOW")

    def test_a_model_that_returns_nothing_falls_back(self):
        reader = SignReader(api_key="k")
        reader._ask = lambda gloss, language: ""
        self.assertEqual(run(reader.sentence_for(["HELP"])), "HELP")


class ReadingGloss(unittest.TestCase):
    def setUp(self):
        self.reader = SignReader(api_key="k")
        self.seen = []

        def ask(gloss, language):
            self.seen.append((gloss, language))
            return "I am waiting at Gate 2."

        self.reader._ask = ask

    def test_the_sentence_is_returned(self):
        self.assertEqual(
            run(self.reader.sentence_for(["I", "WAIT"])), "I am waiting at Gate 2."
        )

    def test_empty_signs_are_dropped_before_asking(self):
        run(self.reader.sentence_for(["I", "  ", "", "WAIT"]))
        self.assertEqual(self.seen[0][0], "I WAIT")

    def test_nothing_signed_asks_nothing(self):
        self.assertEqual(run(self.reader.sentence_for([])), "")
        self.assertEqual(run(self.reader.sentence_for(["", "  "])), "")
        self.assertEqual(self.seen, [])

    def test_the_reading_language_is_passed_through(self):
        run(self.reader.sentence_for(["I", "WAIT"], language="hi"))
        self.assertEqual(self.seen[0][1], "hi")


class RoutingSignRequests(unittest.TestCase):
    """Signs and typed speech arrive on the same connection, by type."""

    def setUp(self):
        self.spoken, self.read = [], []

        async def speak(extension, text, voice=None):
            self.spoken.append(text)
            return True

        async def interpret(extension, gloss, language=None):
            self.read.append((extension, gloss, language))
            return "I am waiting at Gate 2."

        self.server = ControlServer(speak, interpret)

    def _post(self, payload):
        return run(
            self.server._dispatch(
                {"method": "POST", "path": "/say", "body": json.dumps(payload)}
            )
        )

    def test_signs_are_read_not_spoken(self):
        status, payload = self._post(
            {"type": "sign", "from": "8043513852", "gloss": ["I", "WAIT"]}
        )
        self.assertEqual(status, 200)
        self.assertEqual(payload["text"], "I am waiting at Gate 2.")
        # Nothing is said aloud: the user confirms it first.
        self.assertEqual(self.spoken, [])

    def test_typed_speech_still_goes_straight_out(self):
        status, _ = self._post(
            {"type": "say", "from": "8043513852", "text": "I am here."}
        )
        self.assertEqual(status, 200)
        self.assertEqual(self.spoken, ["I am here."])
        self.assertEqual(self.read, [])

    def test_gloss_sent_as_one_string_is_accepted(self):
        self._post({"type": "sign", "from": "8043513852", "gloss": "I WAIT GATE"})
        self.assertEqual(self.read[0][1], ["I", "WAIT", "GATE"])

    def test_signs_with_no_extension_are_refused(self):
        status, _ = self._post({"type": "sign", "gloss": ["I"]})
        self.assertEqual(status, 400)

    def test_an_empty_sequence_is_refused(self):
        status, _ = self._post({"type": "sign", "from": "8043513852", "gloss": []})
        self.assertEqual(status, 400)


if __name__ == "__main__":
    unittest.main()
