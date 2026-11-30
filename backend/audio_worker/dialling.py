"""Turning what someone typed into a number Asterisk will dial.

The dialplan already copes with the shapes an Indian phone number arrives in —
ten digits, a leading zero, +91, an international 00 prefix. The assistant
bypasses the dialplan (it originates straight into AudioSocket), so it has to do
the same normalisation itself. Getting this wrong dials a real stranger, so it
is worth its own module and its own tests.
"""

from __future__ import annotations

import re

DIGITS = re.compile(r"[^\d+]")


def to_e164(phone: str, country: str = "91") -> str:
    """The number in +CC form, or "" if it is not a number we can dial.

    Refusing is the right answer for anything unrecognised. A number guessed
    wrong is a call to a stranger who then has an AI assistant talking at them.
    """
    if not phone:
        return ""
    cleaned = DIGITS.sub("", phone.strip())
    # A plus is only meaningful at the front.
    plus = cleaned.startswith("+")
    cleaned = cleaned.replace("+", "")
    if not cleaned:
        return ""

    if plus:
        return "+" + cleaned if 8 <= len(cleaned) <= 15 else ""
    # 00 is how the rest of the world is dialled from India.
    if cleaned.startswith("00"):
        rest = cleaned[2:]
        return "+" + rest if 8 <= len(rest) <= 15 else ""
    # A leading zero is the domestic long-distance prefix, not part of the number.
    if cleaned.startswith("0"):
        cleaned = cleaned.lstrip("0")
    if len(cleaned) == 10:
        return "+" + country + cleaned
    # Already carries the country code.
    if len(cleaned) == 12 and cleaned.startswith(country):
        return "+" + cleaned
    return ""


def channel_for(phone: str, trunk: str = "airtel") -> str:
    """The PJSIP channel string for calling [phone], or "" if it is unusable."""
    number = to_e164(phone)
    return "PJSIP/{}@{}".format(number, trunk) if number else ""
