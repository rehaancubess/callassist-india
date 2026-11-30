"""Round-tripping call audio through G.711.

This replaced resampling 8 kHz up to 24 kHz and back. The source is 8 kHz, so
the trip upward carried no information and the trip down was where the audio
picked up its edge.
"""

import math
import struct
import unittest

from audio_worker import companding
from audio_worker.companding import Companding


def tone(samples=160, hz=440, rate=8000, level=8000):
    """A frame of clean sine, like a voice fundamental."""
    return b"".join(
        struct.pack("<h", int(level * math.sin(2 * math.pi * hz * i / rate)))
        for i in range(samples)
    )


@unittest.skipUnless(companding.available(), "audioop is gone from this Python")
class RoundTrip(unittest.TestCase):
    def test_a_frame_comes_back_the_same_length(self):
        # Asterisk expects exact 20 ms frames; a short one is a malformed packet.
        for flavour in ("pcma", "pcmu"):
            codec = Companding(flavour)
            out = codec.from_wire(codec.to_wire(tone()))
            self.assertEqual(len(out), 320, flavour)

    def test_g711_halves_the_bytes_on_the_wire(self):
        codec = Companding("pcma")
        self.assertEqual(len(codec.to_wire(tone())), 160)

    def test_the_waveform_survives_recognisably(self):
        # G.711 is lossy by design. What matters is that speech stays speech:
        # the error should sit well below the signal, not rival it.
        codec = Companding("pcma")
        original = tone()
        back = codec.from_wire(codec.to_wire(original))
        pairs = [
            (struct.unpack("<h", original[i : i + 2])[0],
             struct.unpack("<h", back[i : i + 2])[0])
            for i in range(0, len(original), 2)
        ]
        signal = sum(a * a for a, _ in pairs) or 1
        noise = sum((a - b) ** 2 for a, b in pairs)
        self.assertGreater(10 * math.log10(signal / max(noise, 1)), 30)

    def test_silence_stays_silence(self):
        codec = Companding("pcma")
        quiet = codec.from_wire(codec.to_wire(b"\x00" * 320))
        peak = max(
            abs(struct.unpack("<h", quiet[i : i + 2])[0])
            for i in range(0, len(quiet), 2)
        )
        self.assertLess(peak, 64)

    def test_both_flavours_name_the_format_the_api_expects(self):
        self.assertEqual(Companding("pcma").wire_format, "audio/pcma")
        self.assertEqual(Companding("pcmu").wire_format, "audio/pcmu")

    def test_an_unknown_flavour_is_refused_rather_than_guessed(self):
        with self.assertRaises(ValueError):
            Companding("mp3")


if __name__ == "__main__":
    unittest.main()
