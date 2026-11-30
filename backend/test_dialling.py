"""Normalising a phone number before the assistant dials it.

Worth testing properly: the failure mode is not an error message, it is an AI
assistant phoning a stranger.
"""

import unittest

from audio_worker.dialling import channel_for, to_e164


class IndianNumbers(unittest.TestCase):
    def test_ten_digits_get_the_country_code(self):
        self.assertEqual(to_e164("9876543210"), "+919876543210")

    def test_a_leading_zero_is_the_trunk_prefix_not_the_number(self):
        self.assertEqual(to_e164("09876543210"), "+919876543210")

    def test_already_e164_is_left_alone(self):
        self.assertEqual(to_e164("+919876543210"), "+919876543210")

    def test_twelve_digits_starting_with_91_are_understood(self):
        self.assertEqual(to_e164("919876543210"), "+919876543210")

    def test_spacing_and_punctuation_are_ignored(self):
        for written in ("98765 43210", "98765-43210", "(098765) 43210", " 9876543210 "):
            self.assertEqual(to_e164(written), "+919876543210", written)


class InternationalNumbers(unittest.TestCase):
    def test_the_00_prefix_becomes_a_plus(self):
        self.assertEqual(to_e164("0044207946095"), "+44207946095")

    def test_a_plus_number_is_kept_whatever_the_country(self):
        self.assertEqual(to_e164("+442079460958"), "+442079460958")


class NumbersWeRefuseToDial(unittest.TestCase):
    """Every one of these would otherwise ring somebody."""

    def test_nothing_is_refused(self):
        for junk in ("", "   ", "+", "abc", "-"):
            self.assertEqual(to_e164(junk), "", repr(junk))

    def test_too_short_is_refused(self):
        for short in ("12345", "98765", "0", "+123"):
            self.assertEqual(to_e164(short), "", short)

    def test_too_long_is_refused(self):
        self.assertEqual(to_e164("+1234567890123456789"), "")

    def test_an_odd_length_is_refused_rather_than_guessed(self):
        # Eleven digits is not a shape we recognise, so we do not invent one.
        self.assertEqual(to_e164("98765432101"), "")


class BuildingTheChannel(unittest.TestCase):
    def test_the_trunk_is_used(self):
        self.assertEqual(channel_for("9876543210"), "PJSIP/+919876543210@airtel")

    def test_a_named_trunk_is_used(self):
        self.assertEqual(
            channel_for("9876543210", trunk="other"), "PJSIP/+919876543210@other"
        )

    def test_an_unusable_number_yields_no_channel(self):
        self.assertEqual(channel_for("nope"), "")


if __name__ == "__main__":
    unittest.main()
