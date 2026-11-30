"""Checks the AudioSocket codec against the shapes Asterisk actually sends."""
import asyncio, math, struct, sys, unittest, uuid
from audio_worker import protocol
from audio_worker.server import AudioSocketServer, EchoHandler, CallStats


def tone(ms=20, hz=440, amp=0.5):
    n = protocol.SAMPLE_RATE * ms // 1000
    return b"".join(
        struct.pack("<h", int(amp * 32767 * math.sin(2 * math.pi * hz * i / protocol.SAMPLE_RATE)))
        for i in range(n)
    )


class Framing(unittest.TestCase):
    def test_frame_geometry_matches_asterisk(self):
        self.assertEqual(protocol.FRAME_BYTES, 320)   # 20ms @ 8kHz, 16-bit
        self.assertEqual(protocol.HEADER_SIZE, 3)

    def test_round_trip(self):
        raw = protocol.encode_audio(tone())
        kind, length = protocol.HEADER.unpack(raw[:3])
        self.assertEqual(kind, protocol.TYPE_AUDIO)
        self.assertEqual(length, protocol.FRAME_BYTES)
        self.assertEqual(raw[3:], tone())

    def test_uuid_message_decodes(self):
        call = uuid.uuid4()
        msg = protocol.Message(protocol.TYPE_UUID, call.bytes)
        self.assertEqual(msg.call_id(), str(call))

    def test_oversize_payload_is_rejected(self):
        with self.assertRaises(ValueError):
            protocol.encode(protocol.TYPE_AUDIO, b"\x00" * 70000)

    def test_rms_separates_silence_from_speech(self):
        self.assertLess(protocol.rms(b"\x00" * 320), 0.001)
        self.assertGreater(protocol.rms(tone()), 0.1)


class Diagnosis(unittest.TestCase):
    """The verdict is the whole point of the bring-up mode — it has to be right."""

    def test_no_audio(self):
        self.assertIn("NO AUDIO", CallStats().verdict())

    def test_all_silence_is_not_reported_as_healthy(self):
        s = CallStats()
        for _ in range(50):
            s.record(b"\x00" * 320)
        self.assertIn("SILENCE", s.verdict())

    def test_real_audio_is_healthy(self):
        s = CallStats()
        for _ in range(50):
            s.record(tone())
        self.assertIn("HEALTHY", s.verdict())

    def test_malformed_frames_are_flagged(self):
        s = CallStats()
        for _ in range(10):
            s.record(tone())
        s.record(tone(ms=7))
        self.assertIn("MALFORMED", s.verdict())


class Echo(unittest.TestCase):
    def test_holds_back_before_playing_and_then_returns_audio(self):
        async def run():
            h = EchoHandler(delay_ms=100)   # 5 frames
            frame = tone()
            for _ in range(10):
                await h.on_audio(frame)
            early = [await h.next_playback() for _ in range(5)]
            self.assertTrue(all(x is None for x in early), "should prime first")
            self.assertEqual(await h.next_playback(), frame)
        asyncio.get_event_loop().run_until_complete(run())


class Wire(unittest.TestCase):
    """Drives the real server over a real socket, the way Asterisk does."""

    def test_server_reads_a_call_and_echoes_it_back(self):
        async def run():
            server = AudioSocketServer("127.0.0.1", 0, handler_factory=lambda: EchoHandler(delay_ms=20))
            srv = await asyncio.start_server(server._on_connection, "127.0.0.1", 0)
            port = srv.sockets[0].getsockname()[1]

            reader, writer = await asyncio.open_connection("127.0.0.1", port)
            call = uuid.uuid4()
            writer.write(protocol.encode(protocol.TYPE_UUID, call.bytes))
            for _ in range(20):
                writer.write(protocol.encode_audio(tone()))
            await writer.drain()

            # The server should send our audio back out.
            header = await asyncio.wait_for(reader.readexactly(3), timeout=5)
            kind, length = protocol.HEADER.unpack(header)
            body = await asyncio.wait_for(reader.readexactly(length), timeout=5)
            self.assertEqual(kind, protocol.TYPE_AUDIO)
            self.assertEqual(body, tone())

            writer.write(protocol.encode_terminate())
            await writer.drain()
            writer.close()
            srv.close()
        asyncio.get_event_loop().run_until_complete(run())


if __name__ == "__main__":
    unittest.main(verbosity=2)
