"""Rate conversion has to survive a round trip through the telephone network."""
import math, struct, unittest
from audio_worker import resample, protocol


def tone(ms, rate, hz=440, amp=0.6):
    n = rate * ms // 1000
    return b"".join(
        struct.pack("<h", int(amp * 32767 * math.sin(2 * math.pi * hz * i / rate)))
        for i in range(n)
    )


class Rates(unittest.TestCase):
    def test_upsample_triples_the_sample_count(self):
        up = resample.to_openai()
        out = up(tone(20, 8000))
        # 20ms at 24kHz is 480 samples; allow a sample or two of filter lead-in.
        self.assertAlmostEqual(len(out) // 2, 480, delta=4)

    def test_downsample_thirds_it(self):
        down = resample.to_telephony()
        out = down(tone(20, 24000))
        self.assertAlmostEqual(len(out) // 2, 160, delta=4)

    def test_duration_is_preserved_across_conversion(self):
        up = resample.to_openai()
        src = tone(100, 8000)
        out = up(src)
        self.assertAlmostEqual(
            resample.duration_ms(out, 24000),
            resample.duration_ms(src, 8000),
            delta=1.0,
        )

    def test_streaming_frames_match_one_big_conversion(self):
        """State must carry across frames, or every 20ms boundary clicks."""
        src = tone(200, 8000)
        whole = resample.to_openai()(src)

        streamed, up = b"", resample.to_openai()
        for i in range(0, len(src), protocol.FRAME_BYTES):
            streamed += up(src[i : i + protocol.FRAME_BYTES])

        self.assertAlmostEqual(len(streamed), len(whole), delta=8)

    def test_round_trip_preserves_the_signal(self):
        src = tone(100, 8000)
        there = resample.to_openai()(src)
        back = resample.to_telephony()(there)
        self.assertAlmostEqual(protocol.rms(back), protocol.rms(src), delta=0.05)

    def test_silence_stays_silent(self):
        self.assertLess(protocol.rms(resample.to_openai()(b"\x00" * 320)), 0.001)

    def test_empty_input_is_safe(self):
        self.assertEqual(resample.to_openai()(b""), b"")

    def test_pure_python_fallback_agrees_with_audioop(self):
        if not resample._HAVE_AUDIOOP:
            self.skipTest("audioop unavailable")
        src = tone(100, 8000)
        fast = resample.to_openai()(src)
        slow = resample._fallback(src, 8000, 24000)
        self.assertAlmostEqual(len(fast), len(slow), delta=8)
        self.assertAlmostEqual(protocol.rms(fast), protocol.rms(slow), delta=0.05)


if __name__ == "__main__":
    unittest.main(verbosity=2)
