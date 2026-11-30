"""How a typed sentence survives the trip through the dialplan."""

import asyncio
import base64
import json
import unittest

from audio_worker.control import ControlServer

# One loop for the module, left open on purpose: another suite runs a real
# server on it and closing it out from under that suite is not this module's
# business.
LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


SENTENCE = {
    "type": "say",
    "from": "8043513852",
    "text": "I am waiting outside Gate 2, near the pharmacy.",
    "voice": "warmFemale",
}


class Receiving(unittest.TestCase):
    def setUp(self):
        self.spoken = []

        async def speak(extension, text, voice=None):
            self.spoken.append((extension, text, voice))
            return True

        self.server = ControlServer(speak)

    def _say(self, path, body=""):
        return run(
            self.server._dispatch({"method": "GET", "path": path, "body": body})
        )

    def test_a_json_body_is_spoken(self):
        status, _ = self._say("/say", json.dumps(SENTENCE))
        self.assertEqual(status, 200)
        self.assertEqual(self.spoken[0][1], SENTENCE["text"])

    def test_a_base64_query_is_spoken(self):
        encoded = base64.b64encode(json.dumps(SENTENCE).encode()).decode()
        status, _ = self._say("/say?b64=" + encoded)
        self.assertEqual(status, 200)
        self.assertEqual(
            self.spoken[0], ("8043513852", SENTENCE["text"], "warmFemale")
        )

    def test_a_plus_that_became_a_space_in_transit_is_restored(self):
        # Query strings decode '+' as a space; base64 uses '+' as a digit.
        encoded = base64.b64encode(json.dumps(SENTENCE).encode()).decode()
        status, _ = self._say("/say?b64=" + encoded.replace("+", " "))
        self.assertEqual(status, 200)
        self.assertEqual(self.spoken[0][1], SENTENCE["text"])

    def test_commas_in_the_sentence_survive(self):
        # The bug this route exists to dodge, checked on real punctuation.
        self.assertIn(",", SENTENCE["text"])
        encoded = base64.b64encode(json.dumps(SENTENCE).encode()).decode()
        self._say("/say?b64=" + encoded)
        self.assertEqual(self.spoken[0][1], SENTENCE["text"])

    def test_the_url_safe_alphabet_is_accepted(self):
        # What the app sends: '-' and '_' rather than '+' and '/'.
        encoded = base64.urlsafe_b64encode(json.dumps(SENTENCE).encode()).decode()
        status, _ = self._say("/say?b64=" + encoded)
        self.assertEqual(status, 200)
        self.assertEqual(self.spoken[0][1], SENTENCE["text"])

    def test_a_shredded_payload_is_refused_rather_than_half_spoken(self):
        status, payload = self._say("/say", '{"type":"say"')
        self.assertEqual(status, 400)
        self.assertEqual(self.spoken, [])

    def test_unknown_paths_are_refused(self):
        status, _ = self._say("/anything")
        self.assertEqual(status, 404)


class WhenTheUserIsNotOnACall(unittest.TestCase):
    def test_it_reports_failure_so_the_app_can_say_so(self):
        async def speak(extension, text, voice=None):
            return False

        server = ControlServer(speak)
        status, payload = run(
            server._dispatch(
                {"method": "POST", "path": "/say", "body": json.dumps(SENTENCE)}
            )
        )
        self.assertEqual(status, 409)
        self.assertFalse(payload["ok"])


if __name__ == "__main__":
    unittest.main()
