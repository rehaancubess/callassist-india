"""Ringing again when nobody picked up.

The user picks a gap when they ask for the call — don't retry, 5, 15, 30 or 60
minutes — and the call is tried up to three more times if it rings out, is
busy, or cannot connect. A call that was answered is never retried, including
one that went to voicemail: somebody's phone took it, and ringing a person back
four times because their voicemail picked up is harassment, not persistence.

Kept apart from the worker so the decision can be tested without a PBX.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import Dict, Optional, Tuple

# The only gaps on offer. Anything else from the wire means "don't".
CHOICES = (0, 5, 15, 30, 60)

# Retries after the first try.
MAX_RETRIES = 3


def minutes_of(value) -> int:
    """The retry gap a request asked for, or 0 when it is not one we offer."""
    try:
        minutes = int(value or 0)
    except (TypeError, ValueError):
        return 0
    return minutes if minutes in CHOICES else 0


def attempt_of(value) -> int:
    """Which retry a queued call is, clamped to what is possible."""
    try:
        attempt = int(value or 0)
    except (TypeError, ValueError):
        return 0
    return max(0, min(attempt, MAX_RETRIES))


def end_reason(reason: str) -> str:
    """Why a call did not connect, as the app labels it.

    Asterisk reports the last state the far end reached: 1 and 3 both mean it
    rang and nobody took it (3 is still ringing when the timeout fired), 5 is
    busy, and everything else is a call that could not be put through.
    """
    code = str(reason or "").strip()
    if code in ("1", "3"):
        return "noAnswer"
    if code == "5":
        return "busy"
    return "failed"


def next_try(details: Dict, now: Optional[datetime] = None) -> Optional[Tuple[datetime, Dict]]:
    """When to ring again, and the request to queue — or None to give up.

    Only for calls the user placed; an inbound call has nobody to ring back.
    """
    minutes = minutes_of(details.get("retryMinutes"))
    attempt = attempt_of(details.get("attempt"))
    if not minutes or attempt >= MAX_RETRIES:
        return None
    at = (now or datetime.now()).replace(microsecond=0) + timedelta(minutes=minutes)
    queued = dict(details)
    queued["attempt"] = attempt + 1
    queued["when"] = at.strftime("%Y-%m-%dT%H:%M:%S")
    return at, queued


def when_label(at: datetime, now: Optional[datetime] = None) -> str:
    """"3:45 PM today", in the shape the app shows for a booked call."""
    today = (now or datetime.now()).date()
    hour = at.hour % 12 or 12
    part = "AM" if at.hour < 12 else "PM"
    days = (at.date() - today).days
    day = "today" if days == 0 else "tomorrow" if days == 1 else "on {}/{}".format(at.day, at.month)
    return "{}:{:02d} {} {}".format(hour, at.minute, part, day)


def waiting_summary(why: str, at: datetime, attempt: int, now: Optional[datetime] = None) -> str:
    """What the user reads while a retry is booked."""
    return "{} Trying again at {} (retry {} of {}).".format(
        why.strip(), when_label(at, now), attempt, MAX_RETRIES
    ).strip()


def final_summary(why: str, attempt: int) -> str:
    """What the user reads when the last try did not connect either."""
    if attempt <= 0:
        return why.strip()
    tries = attempt + 1
    return "{} I tried {} times, so I have stopped.".format(why.strip(), tries)
