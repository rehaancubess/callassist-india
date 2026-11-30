"""The watcher must tap CallCentral's calls and nothing else."""
import asyncio, unittest
from audio_worker.calls import CallWatcher


class FakeAri:
    def __init__(self): self.tapped, self.released = [], []
    async def tap(self, channel, ext): self.tapped.append((channel, ext)); return True
    async def release(self, ext): self.released.append(ext)


def run(coro): return asyncio.run(coro)


class Watching(unittest.TestCase):
    def setUp(self):
        self.ari = FakeAri()
        self.w = CallWatcher(self.ari, {"8043513852", "8043513853"})

    def bridge(self, channel, uid="1.1"):
        return {"event": "BridgeEnter", "channel": channel, "uniqueid": uid}

    def test_taps_a_callcentral_call(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/8043513852-0000001a", "1787.42")))
        # ARI addresses channels by unique id, not by name.
        self.assertEqual(self.ari.tapped, [("1787.42", "8043513852")])

    def test_ignores_the_other_project_on_this_pbx(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/8035229475-0000001a")))
        self.assertEqual(self.ari.tapped, [], "must not tap Yandle's calls")

    def test_ignores_the_trunk_leg(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/airtel-0000001a")))
        self.assertEqual(self.ari.tapped, [])

    def test_ignores_a_desk_phone_extension(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/8043513851-0000001a")))
        self.assertEqual(self.ari.tapped, [])

    def test_does_not_tap_the_same_call_twice(self):
        for _ in range(3):
            run(self.w.on_ami_event(self.bridge("PJSIP/8043513852-0000001a")))
        self.assertEqual(len(self.ari.tapped), 1)

    def test_releases_on_hangup(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/8043513852-0000001a", "77.7")))
        run(self.w.on_ami_event({"event": "Hangup", "uniqueid": "77.7"}))
        self.assertEqual(self.ari.released, ["8043513852"])

    def test_hangup_of_an_untapped_call_is_harmless(self):
        run(self.w.on_ami_event({"event": "Hangup", "uniqueid": "99.9"}))
        self.assertEqual(self.ari.released, [])

    def test_a_second_call_after_hangup_taps_again(self):
        run(self.w.on_ami_event(self.bridge("PJSIP/8043513852-0000001a", "1.1")))
        run(self.w.on_ami_event({"event": "Hangup", "uniqueid": "1.1"}))
        run(self.w.on_ami_event(self.bridge("PJSIP/8043513852-0000002b", "2.2")))
        self.assertEqual(len(self.ari.tapped), 2)

    def test_hangup_diagnostics_survive_bridge_leave(self):
        own = dict(self.bridge("PJSIP/8043513852-0000001a", "1.1"), bridgeuniqueid="b")
        peer = dict(self.bridge("PJSIP/airtel-0000001b", "1.2"), bridgeuniqueid="b")
        run(self.w.on_ami_event(own))
        run(self.w.on_ami_event(peer))
        run(self.w.on_ami_event({"event": "BridgeLeave", "uniqueid": "1.1", "bridgeuniqueid": "b"}))
        with self.assertLogs("audio_worker.calls", level="INFO") as logs:
            run(self.w.on_ami_event({"event": "Hangup", "uniqueid": "1.2", "cause": "16"}))
            run(self.w.on_ami_event({"event": "Hangup", "uniqueid": "1.1", "cause": "16"}))
        self.assertIn("side=peer", logs.output[0])
        self.assertIn("cause=16", logs.output[0])
        self.assertIn("side=app", logs.output[1])
        self.assertEqual(self.w._diagnostic_legs, {})
        self.assertEqual(self.ari.released, ["8043513852"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
