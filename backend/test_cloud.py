"""Writing an assistant call's result to the user's own Firestore.

The worker holds an admin credential, which bypasses the security rules the app
is held to. So the paths it writes are built here from a looked-up uid, never
taken from the message that arrived — a worker that writes where it is told is
one bad message away from writing into somebody else's account.
"""

import unittest

from audio_worker.cloud import EXTENSION, Cloud


class RefusingToWriteAnywhere(unittest.TestCase):
    def setUp(self):
        self.cloud = Cloud(key_path="/nonexistent")

    def test_our_own_extensions_are_recognised(self):
        for ours in ("8043513852", "8043513859", "8043513850"):
            self.assertTrue(EXTENSION.match(ours), ours)

    def test_invalid_endpoint_identifiers_are_refused(self):
        # Numeric shape is checked before server-owned pool lookup.
        for theirs in ("../users/other", "7001\r\n", "abc", "", "1" * 17):
            self.assertIsNone(EXTENSION.match(theirs), theirs)

    def test_no_lookup_happens_without_a_connection(self):
        self.assertIsNone(self.cloud.owner_of("8043513852"))

    def test_a_foreign_extension_is_refused_before_any_lookup(self):
        self.assertIsNone(self.cloud.owner_of("../users/other"))

    def test_saving_without_a_connection_reports_failure(self):
        self.assertFalse(
            self.cloud.save_result("8043513852", "t1", {"done": True}, [])
        )


class StartingUp(unittest.TestCase):
    def test_a_missing_key_is_not_a_crash(self):
        # No credentials is a normal state for a development box. Calls must
        # keep working; only the cloud copy is lost.
        cloud = Cloud(key_path="/nonexistent")
        self.assertFalse(cloud.start())
        self.assertFalse(cloud.available)

    def test_starting_twice_does_not_reconnect(self):
        cloud = Cloud(key_path="/nonexistent")
        cloud.start()
        self.assertFalse(cloud.start())


if __name__ == "__main__":
    unittest.main()
