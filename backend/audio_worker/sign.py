"""Turns recognised Indian Sign Language into a sentence someone can say.

A sign recogniser gives you *gloss*: the content words, in sign order, without
grammar — I WAIT GATE TWO. ISL has no articles, no copula, and marks tense
separately, so gloss read aloud sounds like a telegram. This turns it into the
sentence the signer meant.

The one rule that matters more than fluency: never add a fact that was not
signed. This speaks on behalf of someone who cannot hear what comes out, on a
call they cannot correct mid-sentence. A stilted sentence is a small problem; a
confident invention is a serious one. The app shows the result for confirmation
before anything is spoken, and that check only works if what it shows is what
was actually signed.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import urllib.request
from typing import List, Optional

log = logging.getLogger("audio_worker.sign")

CHAT_URL = "https://api.openai.com/v1/chat/completions"
DEFAULT_MODEL = "gpt-5.4-mini"

INSTRUCTIONS = """You turn Indian Sign Language gloss into one spoken sentence.

Gloss is the sequence of signs made, in sign order, without grammar. Your job is
grammar only: add the articles, copula, and tense that ISL leaves out, and put
the words in spoken order.

Rules, in order of importance:
1. Add no information. Every noun, number, name and negation in your sentence
   must come from the gloss. If the gloss is ambiguous, keep the ambiguity.
2. Never answer, greet, explain, or continue the conversation. You are not
   talking to anyone — you are rewriting one utterance.
3. First person unless the gloss says otherwise. The signer is speaking.
4. One sentence. Short. Plain words someone will hear once, on a phone, and
   have to act on.
5. Keep questions as questions.

Reply with the sentence and nothing else — no quotes, no notes.

WHERE TOILET        -> Where is the toilet?
I WAIT GATE TWO     -> I am waiting at Gate 2.
ME NAME PRIYA       -> My name is Priya.
MEDICINE FINISH NOT -> I have not finished the medicine.
YOU COME WHAT TIME  -> What time are you coming?"""


class SignReader:
    """Reads gloss into a sentence."""

    def __init__(
        self,
        api_key: Optional[str] = None,
        model: str = DEFAULT_MODEL,
    ) -> None:
        self._api_key = api_key or os.environ.get("OPENAI_API_KEY", "")
        self._model = model

    @property
    def configured(self) -> bool:
        return bool(self._api_key)

    async def sentence_for(
        self, gloss: List[str], language: Optional[str] = None
    ) -> str:
        """The sentence [gloss] means, or the plain words joined if we cannot.

        Falling back to the joined gloss is deliberate. If this call fails the
        user still has something to send, edit and say — losing grammar is a
        far smaller failure than losing their sentence.
        """
        words = [w.strip() for w in gloss if w and w.strip()]
        if not words:
            return ""
        plain = " ".join(words)
        if not self.configured:
            return plain
        try:
            sentence = await asyncio.get_event_loop().run_in_executor(
                None, lambda: self._ask(plain, language)
            )
        except Exception:
            log.exception("could not read the gloss; sending the words as signed")
            return plain
        return sentence or plain

    def _ask(self, gloss: str, language: Optional[str]) -> str:
        prompt = INSTRUCTIONS
        if language:
            prompt += "\n\nReply in this language: " + language
        body = json.dumps(
            {
                "model": self._model,
                "messages": [
                    {"role": "system", "content": prompt},
                    {"role": "user", "content": gloss},
                ],
            }
        ).encode()
        request = urllib.request.Request(CHAT_URL, data=body, method="POST")
        request.add_header("Authorization", "Bearer " + self._api_key)
        request.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(request, timeout=20) as response:
            payload = json.loads(response.read())
        text = payload["choices"][0]["message"]["content"].strip()
        # A model that decides to explain itself must not be read out.
        first = text.splitlines()[0].strip().strip('"').strip()
        log.debug("sign interpretation completed")
        return first
