"""Writes what the assistant did straight to the user's own Firestore.

The point of this is a promise the app cannot keep on its own. A call booked
for eight o'clock is placed by this worker whether or not anyone's phone is
awake, and until now its result travelled back over SIP — so if the app was
closed, backgrounded, or simply out of signal when the call ended, the answer
the user asked for was lost. They would open the app later and find a job that
never came back.

Written from here, the result is already waiting for them.

Everything lands under the user's own document, matching the security rules the
app is held to. The service account bypasses those rules — it is admin — so the
paths are built here rather than taken from the message, and an extension that
is not one of ours is refused. A worker that writes wherever it is told is one
compromised message away from writing into somebody else's account.
"""

from __future__ import annotations

import logging
import os
import re
from typing import Dict, List, Optional

log = logging.getLogger("audio_worker.cloud")

KEY_PATH = os.environ.get(
    "FIREBASE_CREDENTIALS", "/home/astrisk/callcentral/firebase-service-account.json"
)

# Numeric internal endpoints. Ownership is established by the server-owned pool.
EXTENSION = re.compile(r"^[0-9]{4,16}$")

# How many past calls with one number the assistant is reminded of. Enough to
# pick up a thread, short enough that this never becomes a second transcript
# store with its own retention problem.
MEMORY_ENTRIES = 5


def number_key(number: str) -> str:
    """Firestore document id for a phone number: its last ten digits.

    +91 80435 13853, 08043513853 and 8043513853 are one person. Storing them
    as three documents would lose the thread in exactly the case this exists
    for — they missed the call and rang back from the same phone.
    """
    digits = re.sub(r"[^0-9]", "", number or "")
    return digits[-10:] if len(digits) >= 10 else digits


class Cloud:
    """The user's Firestore, as seen from the PBX."""

    def __init__(self, key_path: str = KEY_PATH) -> None:
        self._key_path = key_path
        self._db = None
        self._app = None
        self._started = False

    @property
    def available(self) -> bool:
        return self._db is not None

    def start(self) -> bool:
        """Connects, once. Never raises: losing the cloud must not lose calls."""
        if self._started:
            return self.available
        self._started = True
        if not os.path.exists(self._key_path):
            log.info(
                "no service account at %s — results stay on the phone's own copy",
                self._key_path,
            )
            return False
        try:
            import firebase_admin
            from firebase_admin import credentials, firestore

            app = firebase_admin.initialize_app(
                credentials.Certificate(self._key_path),
                name="callcentral-worker",
            )
            self._app = app
            self._db = firestore.client(app)
            log.info("cloud connected as the worker")
            return True
        except Exception:
            log.exception("could not connect to Firestore; carrying on without it")
            self._db = None
            return False

    # --- Finding the user ----------------------------------------------------

    def reading_language(self, extension: str) -> Optional[str]:
        """The language the user on [extension] reads, as an ISO 639-1 code.

        From the communication profile the app saves. Captions are transcribed
        in it; None leaves the transcriber to detect the language itself.
        """
        uid = self.owner_of(extension)
        if not uid:
            return None
        try:
            doc = self._db.collection("users").document(uid).get()
            profile = (doc.to_dict() or {}).get("communication") or {}
            code = str(profile.get("readingLanguage") or "").strip().lower()
            return code if re.fullmatch(r"[a-z]{2}", code) else None
        except Exception:
            log.exception("could not read the caption language for %s", extension)
            return None

    def owner_of(self, extension: str) -> Optional[str]:
        """The uid holding [extension], from the line pool the app claims from.

        Looked up rather than trusted: the extension arrives with the call, and
        the uid is what decides whose data gets written.
        """
        if not (self.available and EXTENSION.match(extension or "")):
            return None
        try:
            held = self._db.collection("pool").document(extension).get()
            return (held.to_dict() or {}).get("uid") if held.exists else None
        except Exception:
            log.exception("could not find who holds %s", extension)
            return None

    def display_name_of(self, extension: str) -> str:
        """What the owner of [extension] is called, for the assistant to say.

        An assistant answering someone else's phone has to name the person it
        is standing in for — "I'm Asha's AI assistant" — or the caller has no
        idea whose number they reached. Empty is survivable: the prompt falls
        back to a generic phrasing rather than inventing a name.
        """
        uid = self.owner_of(extension)
        if not uid:
            return ""
        try:
            profile = self._db.collection("users").document(uid).get()
            return str((profile.to_dict() or {}).get("name") or "").strip()
        except Exception:
            log.exception("could not read the profile for %s", extension)
            return ""

    # --- Writing -------------------------------------------------------------

    def save_result(
        self,
        extension: str,
        task_id: str,
        outcome: Dict,
        transcript: List[str],
        metadata: Optional[Dict] = None,
    ) -> bool:
        """Saves a finished assistant call where the user will find it.

        [metadata] is for calls the app never created a document for — an
        inbound call the assistant answered exists only from this side, so
        the title, number and status the app renders have to come from here
        too. It is merged last, so it may also override the computed status.
        """
        uid = self.owner_of(extension)
        if not (uid and task_id):
            return False
        try:
            from firebase_admin import firestore
            from datetime import datetime, timezone
            from .privacy import expiry_for
            user = self._db.collection("users").document(uid)
            deletion = self._db.collection("accountDeletions").document(uid)
            task_ref = user.collection("tasks").document(task_id)
            @firestore.transactional
            def save(transaction):
                if deletion.get(transaction=transaction).exists:
                    return False
                profile = user.get(transaction=transaction)
                if not profile.exists:
                    return False
                policy = (profile.to_dict() or {}).get("retention", "sevenDays")
                now = datetime.now(timezone.utc)
                transaction.set(task_ref, {
                    "id": task_id,
                    "status": "done" if outcome.get("done") else "failed",
                    "result": {"outcome": outcome.get("summary", ""),
                               "facts": outcome.get("facts", [])},
                    "next": outcome.get("next", ""),
                    "transcript": [] if policy == "afterCall" else transcript,
                    "transcriptCreatedAt": now,
                    "transcriptExpiresAt": expiry_for(policy, now),
                    "updatedAt": now,
                    **(metadata or {}),
                }, merge=True)
                return True
            if not save(self._db.transaction()):
                return False
            log.info("saved the result of %s to the cloud", task_id)
            return True
        except Exception:
            log.exception("could not save the result of %s", task_id)
            return False


    def mark_task(self, extension: str, task_id: str, fields: Dict) -> bool:
        """Updates a few fields on a task the user already has — "calling now"
        when a booked call or a retry starts ringing.

        Only an existing task, in an account not being deleted: this never
        creates a document of its own.
        """
        uid = self.owner_of(extension)
        if not (uid and task_id and fields):
            return False
        try:
            from datetime import datetime, timezone
            if self._db.collection("accountDeletions").document(uid).get().exists:
                return False
            ref = (self._db.collection("users").document(uid)
                   .collection("tasks").document(task_id))
            if not ref.get().exists:
                return False
            ref.set({**fields, "updatedAt": datetime.now(timezone.utc)}, merge=True)
            return True
        except Exception:
            log.exception("could not update %s", task_id)
            return False

    # --- Remembering a thread with one number --------------------------------

    def remember_call(self, extension: str, number: str, entry: Dict) -> bool:
        """Keeps a short history of what happened with one number.

        This is what lets the assistant pick a thread back up: someone who
        missed the call and rings back should not have to explain themselves,
        and a follow-up should not start from nothing. It lives under the
        user's own document, so account deletion takes it with everything else.
        """
        uid = self.owner_of(extension)
        key = number_key(number)
        if not (uid and key):
            return False
        try:
            from firebase_admin import firestore
            from datetime import datetime, timezone

            user = self._db.collection("users").document(uid)
            memory = user.collection("callMemory").document(key)
            deletion = self._db.collection("accountDeletions").document(uid)

            @firestore.transactional
            def save(transaction):
                if deletion.get(transaction=transaction).exists:
                    return False
                now = datetime.now(timezone.utc)
                current = memory.get(transaction=transaction).to_dict() or {}
                # A retry of the same request replaces its earlier attempt, so
                # three unanswered rings do not push the real thread out.
                entries = [
                    item
                    for item in (current.get("entries") or [])
                    if isinstance(item, dict)
                    and not (entry.get("task") and item.get("task") == entry.get("task"))
                ]
                entries.append({**entry, "at": now})
                transaction.set(
                    memory,
                    {
                        "number": number,
                        "entries": entries[-MEMORY_ENTRIES:],
                        "updatedAt": now,
                    },
                )
                return True

            return save(self._db.transaction())
        except Exception:
            log.exception("could not remember the call with %s", key)
            return False

    def recent_calls(self, extension: str, number: str) -> List[Dict]:
        """What has already happened with this number, oldest first."""
        uid = self.owner_of(extension)
        key = number_key(number)
        if not (uid and key):
            return []
        try:
            doc = (
                self._db.collection("users")
                .document(uid)
                .collection("callMemory")
                .document(key)
                .get()
            )
            entries = (doc.to_dict() or {}).get("entries") or []
            return [item for item in entries if isinstance(item, dict)][
                -MEMORY_ENTRIES:
            ]
        except Exception:
            log.exception("could not read what happened with %s", key)
            return []


def _now():
    from firebase_admin import firestore

    return firestore.SERVER_TIMESTAMP
