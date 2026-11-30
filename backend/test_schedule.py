"""Calls booked for later.

The failure here is silent — nobody notices a call that never happened — so the
queue surviving a restart is the behaviour under test, not an implementation
detail.
"""

import asyncio
import json
import os
import tempfile
import unittest
from datetime import datetime, timedelta

from audio_worker.schedule import Schedule

LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


NOW = datetime(2026, 8, 23, 18, 30)


def at(minutes):
    return (NOW + timedelta(minutes=minutes)).strftime("%Y-%m-%dT%H:%M:%S")


class Queueing(unittest.TestCase):
    def setUp(self):
        self.placed = []
        self.path = os.path.join(tempfile.mkdtemp(), "scheduled.json")

        async def place(task):
            self.placed.append(task)

        self.place = place
        self.schedule = Schedule(place, path=self.path)

    def test_a_call_can_be_booked(self):
        self.assertTrue(self.schedule.add(at(90), {"id": "t1", "phone": "+9198"}))
        self.assertEqual(len(self.schedule.pending()), 1)

    def test_a_time_that_makes_no_sense_is_refused(self):
        for junk in ("later", "", "8pm", "nonsense"):
            self.assertFalse(self.schedule.add(junk, {"id": "t1"}), junk)

    def test_calls_are_kept_in_the_order_they_are_due(self):
        self.schedule.add(at(120), {"id": "late"})
        self.schedule.add(at(30), {"id": "soon"})
        self.assertEqual(
            [job["task"]["id"] for job in self.schedule.pending()], ["soon", "late"]
        )

    def test_a_booked_call_can_be_cancelled(self):
        self.schedule.add(at(90), {"id": "t1"})
        self.assertTrue(self.schedule.cancel("t1"))
        self.assertEqual(self.schedule.pending(), [])

    def test_cancelling_something_that_is_not_queued_says_so(self):
        self.assertFalse(self.schedule.cancel("nope"))


class Firing(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "scheduled.json")
        self.schedule = Schedule(lambda task: None, path=self.path)

    def test_a_call_still_in_the_future_waits(self):
        self.schedule.add(at(60), {"id": "t1"})
        send, stale, keep = self.schedule.due(NOW)
        self.assertEqual(send, [])
        self.assertEqual(len(keep), 1)

    def test_a_call_that_is_due_goes(self):
        self.schedule.add(at(-1), {"id": "t1"})
        send, stale, keep = self.schedule.due(NOW)
        self.assertEqual(len(send), 1)
        self.assertEqual(keep, [])

    def test_a_call_hours_overdue_is_dropped_not_placed(self):
        # After a restart the queue can hold calls whose moment has passed.
        # Ringing someone at midnight about eight o'clock is worse than silence.
        self.schedule.add(at(-240), {"id": "t1"})
        send, stale, keep = self.schedule.due(NOW)
        self.assertEqual(send, [])
        self.assertEqual(len(stale), 1)

    def test_a_dropped_call_is_reported_so_its_card_does_not_wait_forever(self):
        dropped, placed = [], []

        async def place(task):
            placed.append(task)

        async def report(job):
            dropped.append(job["task"]["id"])

        schedule = Schedule(place, path=self.path, on_dropped=report)
        # Real clock here: _fire asks what is due now.
        long_ago = (datetime.now() - timedelta(hours=4)).strftime("%Y-%m-%dT%H:%M:%S")
        schedule.add(long_ago, {"id": "late"})
        run(schedule._fire())
        self.assertEqual(dropped, ["late"])
        self.assertEqual(placed, [])


class SurvivingARestart(unittest.TestCase):
    def setUp(self):
        self.path = os.path.join(tempfile.mkdtemp(), "scheduled.json")

    def _schedule(self):
        return Schedule(lambda task: None, path=self.path)

    def test_booked_calls_are_still_there_after_a_restart(self):
        self._schedule().add(at(90), {"id": "t1", "phone": "+919876543210"})
        # A fresh worker, as a deploy or a reboot would produce.
        revived = self._schedule()
        self.assertEqual(len(revived.pending()), 1)
        self.assertEqual(revived.pending()[0]["task"]["phone"], "+919876543210")

    def test_a_cancelled_call_stays_cancelled_after_a_restart(self):
        first = self._schedule()
        first.add(at(90), {"id": "t1"})
        first.cancel("t1")
        self.assertEqual(self._schedule().pending(), [])

    def test_a_corrupted_queue_does_not_stop_the_worker_starting(self):
        with open(self.path, "w") as f:
            f.write("{ this is not json")
        self.assertEqual(self._schedule().pending(), [])

    def test_a_missing_queue_is_simply_empty(self):
        self.assertEqual(self._schedule().pending(), [])

    def test_the_queue_on_disk_is_valid_json(self):
        self._schedule().add(at(90), {"id": "t1"})
        with open(self.path) as f:
            self.assertEqual(len(json.load(f)), 1)


if __name__ == "__main__":
    unittest.main()
