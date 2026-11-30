"""Converting between the call's linear audio and G.711.

The realtime API will speak G.711 at 8 kHz, which is exactly what the phone
network carries. Sending it that means no rate conversion anywhere: the source
is 8 kHz, so resampling up to 24 kHz adds no information the model can use, and
converting the model's 24 kHz reply back down is where the audio gets its harsh
edge.

G.711 is a logarithmic quantisation designed for speech, and every PSTN call is
already carried in it — so this is not a new loss, it is the same one, applied
once instead of alongside two rate conversions.
"""

from __future__ import annotations

import logging

log = logging.getLogger("audio_worker.companding")

try:  # Removed from the standard library in 3.13.
    import audioop  # type: ignore

    _HAVE_AUDIOOP = True
except ImportError:  # pragma: no cover - depends on the interpreter
    audioop = None  # type: ignore
    _HAVE_AUDIOOP = False

WIDTH = 2  # 16-bit linear

# The wire formats the API understands, and the audioop pair for each.
FORMATS = {
    "pcma": ("audio/pcma", "lin2alaw", "alaw2lin"),
    "pcmu": ("audio/pcmu", "lin2ulaw", "ulaw2lin"),
}


def available() -> bool:
    """Whether G.711 conversion can be done at all on this interpreter."""
    return _HAVE_AUDIOOP


class Companding:
    """Encodes and decodes one call's audio, in one G.711 flavour."""

    def __init__(self, flavour: str = "pcma") -> None:
        if flavour not in FORMATS:
            raise ValueError("unknown G.711 flavour: {}".format(flavour))
        self.flavour = flavour
        self.wire_format, self._encode, self._decode = FORMATS[flavour]

    def to_wire(self, pcm: bytes) -> bytes:
        """8 kHz linear from the call -> G.711 for the model."""
        return getattr(audioop, self._encode)(pcm, WIDTH)

    def from_wire(self, encoded: bytes) -> bytes:
        """G.711 from the model -> 8 kHz linear for the call."""
        return getattr(audioop, self._decode)(encoded, WIDTH)
