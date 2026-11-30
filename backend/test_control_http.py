"""The control endpoint over a real socket.

Every other test calls _dispatch directly. That is useful and it is also how a
broken HTTP reader survived a full green test run: a method added later shared a
name with the one that parses the request, silently replaced it, and every
control request the app made failed on its first line. These tests speak HTTP.
"""

import asyncio
import base64
import json
import unittest

from audio_worker.control import ControlServer

LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


def encode(payload):
    return base64.urlsafe_b64encode(json.dumps(payload).encode()).decode()


class SpeakingHttp(unittest.TestCase):
    def setUp(self):
        self.spoken, self.planned = [], []

        async def speak(extension, text, voice=None):
            self.spoken.append(text)
            return True

        async def plan(extension, payload):
            self.planned.append(payload.get("request"))
            return {"title": "Call Priya", "who": "Priya", "phone": "+919845011234"}

        self.server = ControlServer(speak, None, None, plan, port=0)
        self.listening = run(self.server.start())
        self.port = self.listening.sockets[0].getsockname()[1]

    def tearDown(self):
        self.listening.close()
        run(self.listening.wait_closed())

    async def _get(self, path):
        reader, writer = await asyncio.open_connection("127.0.0.1", self.port)
        writer.write(
            "GET {} HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n".format(
                path
            ).encode()
        )
        await writer.drain()
        raw = (await reader.read()).decode("utf-8", "replace")
        writer.close()
        head, _, body = raw.partition("\r\n\r\n")
        return int(head.split()[1]), json.loads(body or "{}")

    def test_a_typed_sentence_survives_the_whole_http_path(self):
        status, payload = run(
            self._get(
                "/say?b64="
                + encode({"type": "say", "from": "8043513852", "text": "I am here."})
            )
        )
        self.assertEqual(status, 200)
        self.assertTrue(payload["ok"])
        self.assertEqual(self.spoken, ["I am here."])

    def test_a_plan_request_reaches_the_planner(self):
        status, payload = run(
            self._get(
                "/say?b64="
                + encode(
                    {
                        "type": "plan",
                        "from": "8043513852",
                        "request": "call Priya at 8pm",
                        "contacts": [],
                    }
                )
            )
        )
        self.assertEqual(status, 200)
        self.assertEqual(self.planned, ["call Priya at 8pm"])

    def test_a_request_carrying_a_whole_contact_list_still_arrives(self):
        # The plan payload is the largest thing the app sends — the request plus
        # every contact — and it travels in a URL.
        contacts = [
            {"id": "c%d" % i, "name": "Person %d" % i, "phone": "+91984501%04d" % i,
             "role": "Someone"}
            for i in range(40)
        ]
        body = encode(
            {
                "type": "plan",
                "from": "8043513852",
                "request": "call the dentist tomorrow at ten",
                "contacts": contacts,
            }
        )
        self.assertGreater(len(body), 3000)
        status, _ = run(self._get("/say?b64=" + body))
        self.assertEqual(status, 200)
        self.assertEqual(self.planned, ["call the dentist tomorrow at ten"])

    def test_an_unknown_path_is_refused_not_crashed(self):
        status, _ = run(self._get("/nope"))
        self.assertEqual(status, 404)

    def test_a_payload_that_is_not_base64_is_refused_politely(self):
        status, payload = run(self._get("/say?b64=!!!not-base64!!!"))
        self.assertEqual(status, 400)
        self.assertFalse(payload["ok"])


if __name__ == "__main__":
    unittest.main()


class PayloadsThatUsedToVanish(unittest.TestCase):
    """Asterisk discards a SIP MESSAGE body over 1024 bytes — and still says
    202 Accepted, so nothing on the wire ever reports the loss. The app now
    compresses; the server has to understand both forms."""

    def setUp(self):
        self.planned = []

        async def speak(extension, text, voice=None):
            return True

        async def plan(extension, payload):
            self.planned.append(payload.get("request"))
            return {"title": "ok"}

        self.server = ControlServer(speak, None, None, plan, port=0)
        self.listening = run(self.server.start())
        self.port = self.listening.sockets[0].getsockname()[1]

    def tearDown(self):
        self.listening.close()
        run(self.listening.wait_closed())

    async def _get(self, path):
        reader, writer = await asyncio.open_connection("127.0.0.1", self.port)
        writer.write(
            "GET {} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n".format(path).encode()
        )
        await writer.drain()
        raw = (await reader.read()).decode("utf-8", "replace")
        writer.close()
        head, _, body = raw.partition("\r\n\r\n")
        return int(head.split()[1]), json.loads(body or "{}")

    def _payload(self):
        return {
            "type": "plan",
            "from": "8043513852",
            "request": "Ask about the hackathon meeting " * 12,
            "contacts": [
                {"id": "c%d" % i, "name": "Person %d" % i,
                 "phone": "+91 80435 1385%d" % (i % 10), "role": "Someone"}
                for i in range(8)
            ],
        }

    def test_a_compressed_payload_is_understood(self):
        import gzip

        body = base64.urlsafe_b64encode(
            gzip.compress(json.dumps(self._payload()).encode())
        ).decode()
        status, _ = run(self._get("/say?b64=" + body))
        self.assertEqual(status, 200)
        self.assertIn("hackathon", self.planned[0])

    def test_compression_brings_a_real_request_under_asterisks_limit(self):
        import gzip

        raw = json.dumps(self._payload()).encode()
        plain = base64.urlsafe_b64encode(raw).decode()
        packed = base64.urlsafe_b64encode(gzip.compress(raw)).decode()
        self.assertGreater(len(plain), 1024, "this payload should be too big uncompressed")
        self.assertLess(len(packed), 1024, "compression must bring it under the cap")

    def test_an_uncompressed_payload_still_works(self):
        # Builds already on people's phones do not compress.
        body = base64.urlsafe_b64encode(
            json.dumps({"type": "plan", "from": "8043513852", "request": "hi"}).encode()
        ).decode()
        status, _ = run(self._get("/say?b64=" + body))
        self.assertEqual(status, 200)

    def test_something_that_only_looks_gzipped_does_not_crash(self):
        body = base64.urlsafe_b64encode(b"\x1f\x8b not really gzip").decode()
        status, _ = run(self._get("/say?b64=" + body))
        self.assertEqual(status, 400)
