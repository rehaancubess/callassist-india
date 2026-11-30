"""Asterisk AudioSocket framing.

AudioSocket is a plain TCP stream of length-prefixed messages. Asterisk opens
the connection when the dialplan reaches the AudioSocket application, then
sends one audio frame every 20 ms for the life of the call. Anything we write
back is played into the call, which is how text-to-speech will reach the caller.

    +--------+------------------+------------------+
    | type   | length (2 bytes) | payload          |
    | 1 byte | big endian       | `length` bytes   |
    +--------+------------------+------------------+

Audio is signed linear 16-bit, 8 kHz, mono, little endian — 320 bytes per
frame. OpenAI wants 24 kHz PCM16, so resampling happens upstream of this
module, not here.
"""

from __future__ import annotations

import struct
import uuid as uuidlib
from typing import NamedTuple, Optional

HEADER = struct.Struct(">BH")
HEADER_SIZE = HEADER.size

# Message types, from Asterisk's res_audiosocket.
TYPE_TERMINATE = 0x00
TYPE_UUID = 0x01
TYPE_DTMF = 0x03
TYPE_AUDIO = 0x10
TYPE_ERROR = 0xFF

# Asterisk sends slin: 8 kHz, 16-bit, mono.
SAMPLE_RATE = 8000
SAMPLE_WIDTH = 2
FRAME_MS = 20
FRAME_SAMPLES = SAMPLE_RATE * FRAME_MS // 1000  # 160
FRAME_BYTES = FRAME_SAMPLES * SAMPLE_WIDTH  # 320

# Error codes Asterisk may send in a TYPE_ERROR payload.
ERRORS = {
    0x01: "hangup",
    0x02: "frame forwarding",
    0x04: "memory",
}


class Message(NamedTuple):
    kind: int
    payload: bytes

    @property
    def is_audio(self) -> bool:
        return self.kind == TYPE_AUDIO

    @property
    def is_terminate(self) -> bool:
        return self.kind == TYPE_TERMINATE

    def describe(self) -> str:
        if self.kind == TYPE_UUID:
            return "uuid {}".format(self.call_id())
        if self.kind == TYPE_AUDIO:
            return "audio {}B".format(len(self.payload))
        if self.kind == TYPE_DTMF:
            return "dtmf {!r}".format(self.payload.decode("ascii", "replace"))
        if self.kind == TYPE_TERMINATE:
            return "terminate"
        if self.kind == TYPE_ERROR:
            code = self.payload[0] if self.payload else 0
            return "error {}".format(ERRORS.get(code, hex(code)))
        return "unknown 0x{:02x} ({}B)".format(self.kind, len(self.payload))

    def call_id(self) -> Optional[str]:
        """The call's UUID, for a TYPE_UUID message."""
        if self.kind != TYPE_UUID or len(self.payload) != 16:
            return None
        return str(uuidlib.UUID(bytes=self.payload))


def encode(kind: int, payload: bytes = b"") -> bytes:
    if len(payload) > 0xFFFF:
        raise ValueError("AudioSocket payload too large: {}".format(len(payload)))
    return HEADER.pack(kind, len(payload)) + payload


def encode_audio(pcm: bytes) -> bytes:
    """Wraps one frame of 8 kHz signed-linear audio for playback into the call."""
    return encode(TYPE_AUDIO, pcm)


def encode_terminate() -> bytes:
    return encode(TYPE_TERMINATE)


def rms(pcm: bytes) -> float:
    """Loudness of a frame, 0.0 to 1.0.

    Used to tell 'audio is arriving' from 'audio is arriving but it is silence',
    which are very different problems and look identical in a packet count.
    """
    if not pcm:
        return 0.0
    count = len(pcm) // SAMPLE_WIDTH
    if count == 0:
        return 0.0
    total = 0
    for sample, in struct.iter_unpack("<h", pcm[: count * SAMPLE_WIDTH]):
        total += sample * sample
    return (total / count) ** 0.5 / 32768.0


def extension_from_call_id(call_id):
    """Recovers the caller's extension from the AudioSocket UUID.

    AudioSocket gives the worker a UUID and nothing else — no channel name, no
    caller. Rather than query AMI to work out who is on the call, the dialplan
    encodes the extension into the UUID's last group:

        <8 hex of MD5(UNIQUEID)>-....-....-....-00<10-digit extension>

    The first group keeps each call distinct; the last says where captions go.
    """
    if not call_id:
        return None
    tail = call_id.split("-")[-1]
    if len(tail) != 12:
        return None
    extension = tail.lstrip("0")
    if extension.isdigit() and len(extension) >= 3:
        return extension
    return None
