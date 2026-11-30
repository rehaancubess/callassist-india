"""Suggested replies for a live captioned call.

After the other person finishes a sentence, a fast model reads the last few
lines of the call and offers three short replies the user can send with one tap
— spoken into the call like anything they type. The fixed presets on the phone
("I'm coming downstairs") rarely fit what was actually said.

Best effort by design: no key, a slow answer or a malformed one all mean no new
suggestions, and the phone keeps whatever it last showed.
"""

from __future__ import annotations

import json
import logging
import os
import urllib.request
from typing import List, Optional

log = logging.getLogger("audio_worker.suggest")

CHAT_URL = "https://api.openai.com/v1/chat/completions"

# Measured from the PBX on 2026-09-18: 1.4–1.7 s with reasoning off, sensible
# replies. gpt-5.4-nano was slower (2–3.4 s); gpt-4.1-nano was similar in speed
# but a model generation older.
MODEL = "gpt-5.4-mini"

# How much of the call the model sees. Enough to know what is being asked;
# little enough to stay quick and to send as little of the call as possible.
CONTEXT_LINES = 8

MAX_REPLIES = 3
MAX_CHARS = 60

THEIR_LANGUAGE = "Write in the language the other person is speaking."

# On a translated call the conversation below is already in the user's
# language, and a reply has to be read before it is chosen.
READING_LANGUAGE = (
    "Write in {language}. The user reads the replies in it, and the one they "
    "tap is translated before it is spoken."
)

INSTRUCTIONS = """You suggest replies for a deaf, hard of hearing or \
non-speaking person on a phone call. They read the other person's words as \
captions and tap a reply, which is spoken aloud for them.

Return JSON: {"replies": ["...", "...", "..."]} with exactly three replies.
- Each reply is at most 6 words, natural and polite, and answers or moves on \
from the other person's latest line.
- """ + THEIR_LANGUAGE + """
- Never state facts about the user that are not in the conversation: no floor \
numbers, addresses, times, names, amounts or phone numbers. Prefer replies \
that work without them, such as "Please wait at the gate", "One moment \
please" or "Could you repeat that?".
- Make the three replies different from each other.
- Lines starting "You:" are what the user already said. Do not repeat them."""


class Suggester:
    def __init__(self, api_key: Optional[str] = None, model: str = MODEL, timeout: float = 8.0):
        self._api_key = api_key if api_key is not None else os.environ.get("OPENAI_API_KEY", "")
        self._model = model
        self._timeout = timeout

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    def suggest(self, lines: List[str], language: Optional[str] = None) -> List[str]:
        """Three short replies for the conversation so far, or [] on any failure.

        [language] names the language to write them in, for a translated call;
        without it they are written in the other person's.

        Blocking: call it from a thread, never on the loop reading call audio.
        """
        if not (self.configured and lines):
            return []
        instructions = INSTRUCTIONS
        if language:
            instructions = INSTRUCTIONS.replace(
                THEIR_LANGUAGE, READING_LANGUAGE.format(language=language)
            )
        conversation = "\n".join(
            line if line.startswith("You: ") else "Them: " + line
            for line in lines[-CONTEXT_LINES:]
        )
        body = json.dumps(
            {
                "model": self._model,
                "reasoning_effort": "none",
                "response_format": {"type": "json_object"},
                "messages": [
                    {"role": "system", "content": instructions},
                    {"role": "user", "content": conversation},
                ],
            }
        ).encode()
        req = urllib.request.Request(CHAT_URL, data=body, method="POST")
        req.add_header("Authorization", "Bearer " + self._api_key)
        req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=self._timeout) as response:
                payload = json.loads(response.read())
            content = payload["choices"][0]["message"]["content"]
            return clean(json.loads(content).get("replies"))
        except Exception:
            log.warning("no suggested replies this time", exc_info=False)
            return []


def clean(replies) -> List[str]:
    """Up to three distinct, short, non-empty replies — whatever the model sent."""
    if not isinstance(replies, list):
        return []
    out: List[str] = []
    for reply in replies:
        text = " ".join(str(reply or "").split())
        if not text or len(text) > MAX_CHARS or text.lower() in {r.lower() for r in out}:
            continue
        out.append(text)
        if len(out) == MAX_REPLIES:
            break
    return out
