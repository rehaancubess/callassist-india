"""Calls the user asked for later.

"Call Priya at 8" is a promise, and the failure mode is silent: nobody notices
a call that never happened until it is too late to matter. So the queue is
written to disk on every change and re-read at startup — a worker restart, a
deploy, or a power cut must not quietly drop somebody's evening.

Times are naive local time throughout, matching the PBX clock. There is one
PBX serving one country, and adding timezones here would add a way to be wrong
without adding anything that works.
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import tempfile
from datetime import datetime
from typing import Callable, Dict, List, Optional

log = logging.getLogger("audio_worker.schedule")

TICK_SECONDS = 15
# How late a call can fire after a restart before it is dropped as stale.
# Ringing someone about an eight o'clock arrangement at midnight is worse than
# not ringing at all.
STALE_AFTER_MINUTES = 30


class Schedule:
    """Holds calls until they are due, then hands them over to be placed."""

    def __init__(
        self,
        place: Callable,
        path: str = "/home/astrisk/callcentral/scheduled.json",
        on_dropped: Optional[Callable] = None,
    ) -> None:
        self._place = place
        self._path = path
        # Told about a call dropped as too late, so its card on the phone can
        # say so instead of reading "booked" forever.
        self._on_dropped = on_dropped
        self._waiting: List[Dict] = []
        self._load()

    # --- Queue ---------------------------------------------------------------

    def add(self, when: str, payload: Dict) -> bool:
        """Queues [payload] to be placed at [when] (ISO, local)."""
        due = _parse(when)
        if due is None:
            return False
        self._waiting.append({"at": due.strftime("%Y-%m-%dT%H:%M:%S"), "task": payload})
        self._waiting.sort(key=lambda job: job["at"])
        self._save()
        log.info(
            "call to %s queued for %s", payload.get("phone", "?"), due.strftime("%H:%M")
        )
        return True

    def cancel(self, task_id: str) -> bool:
        before = len(self._waiting)
        self._waiting = [
            job for job in self._waiting if job["task"].get("id") != task_id
        ]
        if len(self._waiting) == before:
            return False
        self._save()
        return True

    def cancel_extension(self, extension: str) -> None:
        previous = self._waiting
        self._waiting = [j for j in previous if j["task"].get("from") != extension]
        try:
            self._save()
        except Exception:
            self._waiting = previous
            raise

    def pending(self) -> List[Dict]:
        return list(self._waiting)

    # --- Firing --------------------------------------------------------------

    def due(self, now: Optional[datetime] = None):
        """Splits the queue into what should go now and what is still waiting.

        Anything long overdue is dropped rather than fired: after a restart the
        queue may contain calls whose moment has passed.
        """
        moment = now or datetime.now()
        send, stale, keep = [], [], []
        for job in self._waiting:
            at = _parse(job["at"])
            if at is None or at > moment:
                keep.append(job)
            elif (moment - at).total_seconds() > STALE_AFTER_MINUTES * 60:
                stale.append(job)
            else:
                send.append(job)
        return send, stale, keep

    async def run(self) -> None:
        """Checks the queue on a slow tick, forever."""
        log.info("%d call(s) waiting to be placed", len(self._waiting))
        while True:
            try:
                await self._fire()
            except asyncio.CancelledError:
                raise
            except Exception:
                log.exception("the schedule stumbled; carrying on")
            await asyncio.sleep(TICK_SECONDS)

    async def _fire(self) -> None:
        send, stale, keep = self.due()
        if not (send or stale):
            return
        self._waiting = keep
        self._save()

        for job in stale:
            log.warning(
                "dropping a call to %s that was due at %s — too late to be useful",
                job["task"].get("phone", "?"),
                job["at"],
            )
            if self._on_dropped is not None:
                try:
                    await self._on_dropped(job)
                except Exception:
                    log.exception("could not report a dropped call")
        for job in send:
            try:
                await self._place(job["task"])
            except Exception:
                log.exception("could not place a scheduled call")

    # --- Disk ----------------------------------------------------------------

    def _load(self) -> None:
        try:
            with open(self._path) as f:
                saved = json.load(f)
            if isinstance(saved, list):
                self._waiting = [j for j in saved if isinstance(j, dict) and "at" in j]
        except FileNotFoundError:
            self._waiting = []
        except Exception:
            log.exception("could not read %s; starting with an empty queue", self._path)
            self._waiting = []

    def _save(self) -> None:
        """Writes the queue, atomically.

        Via a temporary file and a rename: a half-written queue read back after
        a crash would lose every call in it, not just the one being added.
        """
        try:
            folder = os.path.dirname(self._path) or "."
            os.makedirs(folder, exist_ok=True)
            handle, temporary = tempfile.mkstemp(dir=folder, suffix=".tmp")
            with os.fdopen(handle, "w") as f:
                json.dump(self._waiting, f)
            os.replace(temporary, self._path)
        except Exception:
            log.exception("could not save the schedule")
            raise


def _parse(value: str) -> Optional[datetime]:
    for shape in ("%Y-%m-%dT%H:%M:%S", "%Y-%m-%dT%H:%M"):
        try:
            return datetime.strptime(str(value).strip(), shape)
        except ValueError:
            continue
    return None
