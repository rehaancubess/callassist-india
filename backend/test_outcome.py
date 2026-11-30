"""Explaining a call that never happened.

Originate is asynchronous, so a call that failed instantly used to look exactly
like one still ringing — the user waiting on a result that was never coming.
Every string here is read by someone who cannot use a phone and has just asked
for help with one.
"""

import unittest

from audio_worker.outcome import blames_the_trunk, explain, is_failure


class TellingFailureFromSuccess(unittest.TestCase):
    def test_an_answered_call_is_not_a_failure(self):
        self.assertFalse(is_failure("Success", "4"))

    def test_answered_wins_even_if_the_response_says_otherwise(self):
        # Reason 4 is answered. Whatever else the event claims, it happened.
        self.assertFalse(is_failure("Failure", "4"))

    def test_a_failure_is_a_failure(self):
        for reason in ("0", "1", "3", "5", "8"):
            self.assertTrue(is_failure("Failure", reason), reason)

    def test_anything_that_is_not_success_counts_as_failure(self):
        self.assertTrue(is_failure("", "1"))
        self.assertTrue(is_failure("Error", "0"))


class SayingWhy(unittest.TestCase):
    def test_no_answer_says_it_rang_out(self):
        self.assertIn("rang out", explain("1"))

    def test_still_ringing_at_the_timeout_is_also_no_answer(self):
        self.assertIn("nobody answered", explain("3"))

    def test_busy_says_busy(self):
        self.assertIn("busy", explain("5"))

    def test_congestion_blames_the_network_not_the_user(self):
        self.assertIn("network", explain("8"))

    def test_an_unknown_reason_still_says_something_actionable(self):
        said = explain("57", "Failure")
        self.assertIn("Check the number", said)

    def test_nothing_at_all_still_produces_a_sentence(self):
        self.assertTrue(explain("", "").strip())

    def test_no_reason_code_ever_reaches_the_user(self):
        for reason in ("0", "1", "2", "3", "5", "8", "57", ""):
            said = explain(reason, "Failure")
            self.assertNotIn(reason or "\\x00", said.replace(" ", ""), reason)
            self.assertNotIn("Reason", said)


class WhoseFaultItLooksLike(unittest.TestCase):
    """Retyping a number that was never the problem wastes the user's time."""

    def test_congestion_points_at_our_telephony(self):
        self.assertTrue(blames_the_trunk("8"))

    def test_an_unknown_start_failure_points_at_our_telephony(self):
        self.assertTrue(blames_the_trunk("0"))

    def test_no_answer_is_not_our_fault(self):
        self.assertFalse(blames_the_trunk("1"))

    def test_busy_is_not_our_fault(self):
        self.assertFalse(blames_the_trunk("5"))


if __name__ == "__main__":
    unittest.main()
