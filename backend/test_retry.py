"""Ringing again when nobody picked up.

The user chose how long to wait; these pin that the choice is honoured, capped,
and never turned into a fourth or fifth call they did not ask for.
"""

import unittest
from datetime import datetime

from audio_worker import retry

NOW = datetime(2026, 9, 16, 15, 30, 12)


def request(**over):
    fields = {"id": "t1", "from": "8043513852", "phone": "9876543210",
              "request": "Ask if Friday works", "retryMinutes": 15}
    fields.update(over)
    return fields


class WhenToRingAgain(unittest.TestCase):
    def test_a_call_that_did_not_connect_is_queued_after_the_chosen_gap(self):
        at, queued = retry.next_try(request(), NOW)
        self.assertEqual(at, datetime(2026, 9, 16, 15, 45, 12))
        self.assertEqual(queued["when"], "2026-09-16T15:45:12")
        self.assertEqual(queued["attempt"], 1)
        # The same job, so the card on the phone updates rather than doubling.
        self.assertEqual(queued["id"], "t1")
        self.assertEqual(queued["request"], "Ask if Friday works")

    def test_it_stops_after_three_retries(self):
        self.assertIsNotNone(retry.next_try(request(attempt=2), NOW))
        self.assertIsNone(retry.next_try(request(attempt=3), NOW))

    def test_dont_retry_means_ring_once(self):
        self.assertIsNone(retry.next_try(request(retryMinutes=0), NOW))
        self.assertIsNone(retry.next_try(request(retryMinutes=None), NOW))

    def test_only_the_offered_gaps_are_honoured(self):
        for minutes in (5, 15, 30, 60):
            self.assertEqual(retry.minutes_of(minutes), minutes)
        for junk in (1, 7, 600, -5, "soon", None):
            self.assertEqual(retry.minutes_of(junk), 0, junk)

    def test_an_attempt_from_the_wire_is_clamped(self):
        self.assertEqual(retry.attempt_of("2"), 2)
        self.assertEqual(retry.attempt_of(99), retry.MAX_RETRIES)
        self.assertEqual(retry.attempt_of("x"), 0)


class WhyItDidNotConnect(unittest.TestCase):
    def test_rang_out_is_no_answer(self):
        self.assertEqual(retry.end_reason("1"), "noAnswer")
        self.assertEqual(retry.end_reason("3"), "noAnswer")

    def test_busy_is_busy(self):
        self.assertEqual(retry.end_reason("5"), "busy")

    def test_anything_else_could_not_connect(self):
        for code in ("0", "2", "8", "", None):
            self.assertEqual(retry.end_reason(code), "failed", code)


class WhatTheUserReads(unittest.TestCase):
    def test_waiting_says_when_and_which_try(self):
        said = retry.waiting_summary(
            "That number was busy.", datetime(2026, 9, 16, 15, 45), 1, NOW)
        self.assertEqual(
            said, "That number was busy. Trying again at 3:45 PM today (retry 1 of 3).")

    def test_the_label_matches_a_booked_call(self):
        self.assertEqual(retry.when_label(datetime(2026, 9, 17, 0, 5), NOW), "12:05 AM tomorrow")
        self.assertEqual(retry.when_label(datetime(2026, 9, 20, 9, 0), NOW), "9:00 AM on 20/9")

    def test_giving_up_says_how_many_times_it_tried(self):
        self.assertEqual(
            retry.final_summary("That number rang out — nobody answered.", 3),
            "That number rang out — nobody answered. I tried 4 times, so I have stopped.")
        self.assertEqual(retry.final_summary("That number was busy.", 0), "That number was busy.")


if __name__ == "__main__":
    unittest.main()
