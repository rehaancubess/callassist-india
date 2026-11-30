"""Rate conversion between the telephone network and OpenAI.

Asterisk speaks 8 kHz signed-linear — the sample rate the PSTN has used for
fifty years. OpenAI's realtime audio is 24 kHz. Every frame therefore crosses a
3x boundary in each direction:

    call  --8k--> [up] --24k--> transcription
    speech <-8k-- [down] <-24k-- text-to-speech

`audioop.ratecv` does this properly in C and keeps filter state across frames,
which matters: converting each 20 ms frame independently produces a click at
every boundary. It is deprecated in 3.11 and gone in 3.13, so there is a pure
Python fallback that the tests check against it.
"""

from __future__ import annotations

import array
from typing import Optional, Tuple

try:  # Python <= 3.12
    import audioop  # type: ignore

    _HAVE_AUDIOOP = True
except ImportError:  # pragma: no cover - exercised on newer interpreters
    audioop = None  # type: ignore
    _HAVE_AUDIOOP = False

TELEPHONY_RATE = 8000
OPENAI_RATE = 24000
WIDTH = 2  # 16-bit


class Resampler:
    """Converts between two rates, carrying filter state between frames.

    One instance per direction per call. Reusing an instance across calls would
    leak the tail of one conversation into the start of the next.
    """

    def __init__(self, source_rate: int, target_rate: int) -> None:
        self.source_rate = source_rate
        self.target_rate = target_rate
        self._state: Optional[Tuple] = None

    def reset(self) -> None:
        self._state = None

    def __call__(self, pcm: bytes) -> bytes:
        if not pcm or self.source_rate == self.target_rate:
            return pcm
        if _HAVE_AUDIOOP:
            converted, self._state = audioop.ratecv(
                pcm, WIDTH, 1, self.source_rate, self.target_rate, self._state
            )
            return converted
        return _fallback(pcm, self.source_rate, self.target_rate)


def to_openai() -> Resampler:
    """8 kHz call audio -> 24 kHz for transcription."""
    return Resampler(TELEPHONY_RATE, OPENAI_RATE)


def to_telephony() -> Resampler:
    """24 kHz synthesised speech -> 8 kHz to play into a call."""
    return Resampler(OPENAI_RATE, TELEPHONY_RATE)


def _fallback(pcm: bytes, source_rate: int, target_rate: int) -> bytes:
    """Linear interpolation, for interpreters without audioop.

    Good enough for telephony, which is band-limited to about 3.4 kHz anyway,
    but it does not carry state between frames — prefer audioop where present.
    """
    samples = array.array("h")
    samples.frombytes(pcm[: len(pcm) - (len(pcm) % WIDTH)])
    if not samples:
        return b""

    count = max(1, round(len(samples) * target_rate / source_rate))
    step = (len(samples) - 1) / count if count > 1 else 0.0
    out = array.array("h", [0]) * count

    for i in range(count):
        pos = i * step
        left = int(pos)
        right = min(left + 1, len(samples) - 1)
        frac = pos - left
        value = samples[left] * (1.0 - frac) + samples[right] * frac
        out[i] = max(-32768, min(32767, int(value)))

    return out.tobytes()


def duration_ms(pcm: bytes, rate: int) -> float:
    return 1000.0 * (len(pcm) / WIDTH) / rate
