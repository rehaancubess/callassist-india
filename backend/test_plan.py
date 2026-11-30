"""Reading "call Priya at 8 and say I'll be 20 minutes" into a plan.

The model writes the language; everything that can ring the wrong phone or fire
at the wrong time is checked here.
"""

import asyncio
import unittest
from datetime import datetime

from audio_worker.plan import Planner, _sanitise, when_of

LOOP = asyncio.new_event_loop()
asyncio.set_event_loop(LOOP)


def run(coro):
    return LOOP.run_until_complete(coro)


NOW = datetime(2026, 8, 23, 18, 30)


class WorkingOutWhen(unittest.TestCase):
    def test_no_time_means_now(self):
        for value in ("now", "", None, "immediately", "ASAP"):
            self.assertEqual(when_of(value, NOW), "now", repr(value))

    def test_a_time_later_today_is_kept(self):
        self.assertEqual(
            when_of("2026-08-23T20:00:00", NOW), "2026-08-23T20:00:00"
        )

    def test_a_time_that_has_passed_today_means_tomorrow(self):
        # Asked at 18:30 for "8 o'clock" and given this morning: they mean the
        # morning, and a plan that never fires is worse than one that asks.
        self.assertEqual(
            when_of("2026-08-23T08:00:00", NOW), "2026-08-24T08:00:00"
        )

    def test_a_timezone_suffix_is_tolerated(self):
        self.assertEqual(
            when_of("2026-08-23T20:00:00+05:30", NOW), "2026-08-23T20:00:00"
        )
        self.assertEqual(when_of("2026-08-23T20:00:00Z", NOW), "2026-08-23T20:00:00")

    def test_a_date_long_past_is_not_rolled_into_tomorrow(self):
        # Rolling last year's date forward by a day would still be wrong, so
        # this falls back to asking rather than inventing a time.
        self.assertEqual(when_of("2020-01-01T09:00:00", NOW), "now")

    def test_nonsense_means_now_rather_than_never(self):
        for junk in ("tomorrowish", "8pm", "later", "{}", "0"):
            self.assertEqual(when_of(junk, NOW), "now", junk)


class CheckingThePlan(unittest.TestCase):
    def _clean(self, **over):
        plan = {
            "title": "Tell Priya you're late",
            "who": "Priya",
            "phone": "+919876543210",
            "contact": "c3",
            "when": "2026-08-23T20:00:00",
            "goal": "Tell her he will be there in 20 minutes.",
            "details": [{"label": "I'll say", "value": "There in 20 minutes"}],
            "missing": [],
        }
        plan.update(over)
        return _sanitise(plan, "call priya at 8", NOW)

    def test_a_complete_plan_survives(self):
        plan = self._clean()
        self.assertEqual(plan["phone"], "+919876543210")
        self.assertEqual(plan["when"], "2026-08-23T20:00:00")
        self.assertEqual(plan["missing"], [])

    def test_no_number_is_always_reported_as_missing(self):
        # Even when the model forgot to say so.
        plan = self._clean(phone="", missing=[])
        self.assertIn("phone", plan["missing"])

    def test_a_number_that_is_present_is_not_reported_missing(self):
        plan = self._clean(missing=["phone"])
        self.assertNotIn("phone", plan["missing"])

    def test_the_request_is_kept_when_no_goal_comes_back(self):
        plan = self._clean(goal="")
        self.assertEqual(plan["goal"], "call priya at 8")

    def test_details_are_capped_and_cleaned(self):
        plan = self._clean(
            details=[
                {"label": "a", "value": "1"},
                {"label": "b", "value": "2"},
                {"label": "c", "value": "3"},
                {"label": "d", "value": "4"},
                "rubbish",
                {"label": "", "value": "5"},
            ]
        )
        self.assertEqual(len(plan["details"]), 3)

    def test_a_reply_that_is_not_a_plan_at_all_is_survivable(self):
        for junk in ([], "nope", None, 7):
            plan = _sanitise(junk, "call priya", NOW)
            self.assertEqual(plan["goal"], "call priya")
            self.assertIn("phone", plan["missing"])


class WithoutAModel(unittest.TestCase):
    def test_the_request_still_becomes_a_usable_plan(self):
        plan = run(Planner(api_key="").plan("Call the clinic and ask about my test"))
        self.assertEqual(plan["goal"], "Call the clinic and ask about my test")
        self.assertIn("phone", plan["missing"])

    def test_an_empty_request_plans_nothing(self):
        self.assertIsNone(run(Planner(api_key="").plan("   ")))

    def test_a_model_that_fails_does_not_lose_the_request(self):
        planner = Planner(api_key="k")
        planner._ask = lambda *a: (_ for _ in ()).throw(OSError("down"))
        plan = run(planner.plan("Call Amma"))
        self.assertEqual(plan["goal"], "Call Amma")


if __name__ == "__main__":
    unittest.main()
