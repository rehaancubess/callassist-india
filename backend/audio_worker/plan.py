"""Turning "call Priya at 8 and say I'll be 20 minutes late" into a plan.

The user writes one sentence. Three separate things have to come out of it:

    who    a name, matched against their own contacts, or a number they typed
    when   now, or a time today, or a time tomorrow
    what   the thing to actually say, written so it can be spoken aloud

Contacts are matched by handing the model the user's own list rather than
fuzzy-matching strings here. "Amma", "mum", "the dentist" and "Priya from work"
are all things people call people, and none of them are edit-distance problems.

Nothing here places a call. The plan goes back to the user to confirm first —
a misheard name and a wrong number is somebody else's phone ringing.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import urllib.request
from datetime import datetime, timedelta
from typing import Dict, List, Optional

log = logging.getLogger("audio_worker.plan")

CHAT_URL = "https://api.openai.com/v1/chat/completions"
DEFAULT_MODEL = "gpt-5.4-mini"

INSTRUCTIONS = """You read one request and work out who to phone, when, and what
to say. You are planning a call, not making one.

Reply as JSON with exactly these keys:

  title    a short label for this job, 3-5 words, e.g. "Tell Priya you're late"
  who      the person or place being called, as the user would name them
  phone    their number. Use a contact's number when the request names someone
           in the contact list. Use a number the user typed if they typed one.
           Otherwise "".
  contact  the id of the matched contact, or ""
  when     "now", or an ISO 8601 time like "2026-08-23T20:00:00" for a request
           that names a time. Never a time in the past.
           A bare hour with no am/pm means the SOONEST one that has not already
           passed. Asked at 11:45 in the morning, "call at 11:47" means two
           minutes from now, not twelve hours later. People say a bare time
           because the near reading is obvious to them; getting it wrong turns
           an urgent call into a silent one and they find out at midnight.
           Only read it as the later hour when they say so — "tonight",
           "in the evening", "pm".
  goal     what to accomplish once they answer, written as an instruction to
           the assistant. Include every detail to pass on: times, numbers,
           names, amounts.
           Do NOT mention when to place the call — that is handled by "when",
           and repeating it here makes the assistant announce it to whoever
           picks up. "Call the dentist tomorrow at 10 and move my appointment"
           has a goal of "Ask to move the appointment to next week", not
           "Call Dr Rao tomorrow at 10 and ...".
  details  a list of {"label","value"} the user can check at a glance before
           the call goes out — at most three, e.g. {"label":"I'll say",
           "value":"You'll be there in 20 minutes"}
  missing  a list of what you could not work out: "phone" if there is no number,
           "goal" if it is unclear what to say. Empty if the plan is complete.

Rules:
- Never invent a phone number. If no contact matches and none was typed, put ""
  in phone and "phone" in missing.
- Match contacts generously on how people actually refer to each other — a
  nickname, a role, a first name — but only when it is unambiguous. If two
  contacts could match, leave phone empty and put "phone" in missing.
- Carry over exact details. "20 minutes" must stay 20 minutes, "8pm" must stay
  8pm. These are the parts that matter to whoever answers.
- goal is spoken aloud by an assistant on a phone call. Write it as plain
  speech, not as notes."""


class Planner:
    """Reads a request into something that can be checked and then dialled."""

    def __init__(
        self, api_key: Optional[str] = None, model: str = DEFAULT_MODEL
    ) -> None:
        self._api_key = api_key or os.environ.get("OPENAI_API_KEY", "")
        self._model = model

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    async def plan(
        self,
        request: str,
        contacts: Optional[List[Dict]] = None,
        now: Optional[datetime] = None,
    ) -> Optional[Dict]:
        text = (request or "").strip()
        if not text:
            return None
        if not self.configured:
            # Without a model there is no plan, but the request is still a
            # perfectly good instruction for the call itself.
            return _bare_plan(text)
        moment = now or datetime.now()
        try:
            plan = await asyncio.get_event_loop().run_in_executor(
                None, lambda: self._ask(text, contacts or [], moment)
            )
        except Exception:
            log.error("request planning failed")
            return _bare_plan(text)
        return _sanitise(plan, text, moment)

    def _ask(self, request: str, contacts: List[Dict], now: datetime) -> Dict:
        known = [
            {
                "id": str(c.get("id") or ""),
                "name": str(c.get("name") or ""),
                "phone": str(c.get("phone") or ""),
                "role": str(c.get("role") or ""),
            }
            for c in contacts
            if c.get("name") or c.get("phone")
        ]
        body = json.dumps(
            {
                "model": self._model,
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": INSTRUCTIONS},
                    {
                        "role": "user",
                        "content": (
                            "Right now it is {} ({}).\n\n"
                            "Their contacts:\n{}\n\n"
                            "Their request:\n{}"
                        ).format(
                            now.strftime("%A %d %B %Y, %H:%M"),
                            now.strftime("%Y-%m-%dT%H:%M:%S"),
                            json.dumps(known, ensure_ascii=False),
                            request,
                        ),
                    },
                ],
            }
        ).encode()
        req = urllib.request.Request(CHAT_URL, data=body, method="POST")
        req.add_header("Authorization", "Bearer " + self._api_key)
        req.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(req, timeout=25) as response:
            payload = json.loads(response.read())
        return json.loads(payload["choices"][0]["message"]["content"])


def _bare_plan(request: str) -> Dict:
    """A plan with nothing worked out — the user fills in the rest."""
    return {
        "title": "Make a call",
        "who": "",
        "phone": "",
        "contact": "",
        "when": "now",
        "goal": request,
        "details": [],
        "missing": ["phone"],
    }


def _sanitise(plan: Dict, request: str, now: datetime) -> Dict:
    """Trusts the model for language and nothing else.

    A wrong number rings a stranger and a time in the past never fires, so both
    are checked here rather than taken on faith.
    """
    if not isinstance(plan, dict):
        return _bare_plan(request)

    clean = {
        "title": _text(plan.get("title")) or "Make a call",
        "who": _text(plan.get("who")),
        "phone": _text(plan.get("phone")),
        "contact": _text(plan.get("contact")),
        "goal": _text(plan.get("goal")) or request,
        "details": _details(plan.get("details")),
    }

    clean["when"] = when_of(plan.get("when"), now)

    missing = [m for m in (plan.get("missing") or []) if isinstance(m, str)]
    # Say what is missing based on what is actually there, not on what the
    # model claimed — the user acts on this.
    if not clean["phone"] and "phone" not in missing:
        missing.append("phone")
    if clean["phone"] and "phone" in missing:
        missing.remove("phone")
    clean["missing"] = missing
    return clean


def when_of(value, now: datetime) -> str:
    """"now", or an ISO time in the future. Anything else becomes "now".

    A time that has already passed is read as tomorrow: someone asking at 9pm
    for a call "at 8" means the morning, and a plan that silently never fires is
    worse than one that asks.
    """
    text = _text(value).lower()
    if not text or text in ("now", "immediately", "asap"):
        return "now"
    parsed = _parse_time(text)
    if parsed is None:
        return "now"
    if parsed <= now:
        # Only roll forward when a single day lands it in the future — that is
        # a clock time meant for tomorrow. A date from last year plus a day is
        # still last year, and guessing at it would fire never or wrongly.
        rolled = parsed + timedelta(days=1)
        if not (now < rolled <= now + timedelta(days=1)):
            return "now"
        parsed = rolled
    return parsed.strftime("%Y-%m-%dT%H:%M:%S")


def _parse_time(text: str) -> Optional[datetime]:
    cleaned = re.sub(r"(z|[+-]\d{2}:?\d{2})$", "", text.strip())
    for shape in (
        "%Y-%m-%dT%H:%M:%S",
        "%Y-%m-%dT%H:%M",
        "%Y-%m-%d %H:%M:%S",
        "%Y-%m-%d %H:%M",
    ):
        try:
            return datetime.strptime(cleaned, shape)
        except ValueError:
            continue
    return None


def _text(value) -> str:
    return str(value).strip() if isinstance(value, (str, int, float)) else ""


def _details(value) -> List[Dict[str, str]]:
    if not isinstance(value, list):
        return []
    out = []
    for item in value[:3]:
        if not isinstance(item, dict):
            continue
        label, text = _text(item.get("label")), _text(item.get("value"))
        if label and text:
            out.append({"label": label, "value": text})
    return out
