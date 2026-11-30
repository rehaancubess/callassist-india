"""Muting on the PBX, so typed speech still reaches the other person.

Measured 2026-09-20: with Mute on in the app for a whole call, the PBX sent no
audio packets at all towards the carrier, and three typed replies that were
synthesised and played never left the box. A whisper only rides on audio
already going to the far end, and a phone that mutes itself sends none.
"""

import json
import unittest

from audio_worker.calls import CallWatcher
from audio_worker.control import ControlServer
from audio_worker.mute import PbxMute
from test_speaking import run

EXTENSION = "8043513854"
CHANNEL = "PJSIP/8043513854-0000001a"


class FakeAmi:
    def __init__(self, response="Success", raises=False, deliver=True):
        self.actions = []
        self.sent = []
        self._response = response
        self._raises = raises
        self._deliver = deliver

    async def _action(self, action, **fields):
        if self._raises:
            raise ConnectionError("AMI is down")
        self.actions.append((action, fields))
        return {"response": self._response, "message": "Channel not existent"}

    async def send_caption(self, extension, payload):
        if not self._deliver:
            raise ConnectionError("phone unreachable")
        self.sent.append((extension, payload))
        return True


class MutingTheMicrophoneOnThePbx(unittest.TestCase):
    def _mute(self, ami, on_a_call=True):
        return PbxMute(ami, lambda ext: CHANNEL if on_a_call else None)

    def test_it_turns_their_microphone_down_to_nothing(self):
        ami = FakeAmi()
        self.assertTrue(run(self._mute(ami).set(EXTENSION, True)))
        self.assertEqual(
            ami.actions,
            [("Setvar", {"Channel": CHANNEL, "Variable": "VOLUME(RX)", "Value": "-32768"})],
        )

    def test_it_never_uses_asterisks_own_mute(self):
        # MuteAudio swaps voice frames for null frames in Asterisk 20, so
        # nothing reaches the far end and typed speech has nothing to ride on
        # — the very thing this exists to avoid. Captured 2026-09-20 18:52:
        # RTP to the carrier stopped while it was on.
        ami = FakeAmi()
        run(self._mute(ami).set(EXTENSION, True))
        run(self._mute(ami).set(EXTENSION, False))
        self.assertNotIn("MuteAudio", [action for action, _ in ami.actions])

    def test_the_phone_is_told_once_it_is_done(self):
        # The phone stops muting itself only when it hears this.
        ami = FakeAmi()
        run(self._mute(ami).set(EXTENSION, True))
        self.assertEqual(ami.sent, [(EXTENSION, {"type": "mute", "on": True})])

    def test_unmuting_is_the_same_the_other_way(self):
        ami = FakeAmi()
        self.assertTrue(run(self._mute(ami).set(EXTENSION, False)))
        # 0 is VOLUME's "leave the audio alone", not "silence".
        self.assertEqual(ami.actions[0][1]["Value"], "0")
        self.assertEqual(ami.sent, [(EXTENSION, {"type": "mute", "on": False})])

    def test_a_refusal_is_never_reported_to_the_phone_as_muted(self):
        # Told "muted" wrongly, the phone would open its microphone again.
        ami = FakeAmi(response="Error")
        self.assertFalse(run(self._mute(ami).set(EXTENSION, True)))
        self.assertEqual(ami.sent, [])

    def test_nothing_is_attempted_when_they_are_not_on_a_call(self):
        ami = FakeAmi()
        self.assertFalse(run(self._mute(ami, on_a_call=False).set(EXTENSION, True)))
        self.assertEqual(ami.actions, [])
        self.assertEqual(ami.sent, [])

    def test_the_pbx_being_unreachable_is_a_no_not_a_crash(self):
        ami = FakeAmi(raises=True)
        self.assertFalse(run(self._mute(ami).set(EXTENSION, True)))
        self.assertEqual(ami.sent, [])

    def test_a_confirmation_that_cannot_be_sent_does_not_undo_the_mute(self):
        ami = FakeAmi(deliver=False)
        self.assertTrue(run(self._mute(ami).set(EXTENSION, True)))


class MutingWhileItIsStillRinging(unittest.TestCase):
    """2026-09-20 18:47: Mute was tapped a second before the call connected.
    The request was refused as "not on a call", the phone stayed muted the old
    way, and two typed replies were lost exactly as before the fix."""

    def setUp(self):
        self.ami = FakeAmi()
        self.channels = {}
        self.now = [1000.0]
        self.mute = PbxMute(self.ami, self.channels.get, clock=lambda: self.now[0])

    def test_it_is_held_and_applied_the_moment_the_call_is_up(self):
        self.assertFalse(run(self.mute.set(EXTENSION, True)))
        self.assertEqual(self.ami.actions, [])

        self.channels[EXTENSION] = CHANNEL
        run(self.mute.call_is_up(EXTENSION))

        self.assertEqual(
            self.ami.actions,
            [("Setvar", {"Channel": CHANNEL, "Variable": "VOLUME(RX)", "Value": "-32768"})],
        )
        # And only now is the phone told it can open its microphone again.
        self.assertEqual(self.ami.sent, [(EXTENSION, {"type": "mute", "on": True})])

    def test_unmuting_before_it_connects_cancels_it(self):
        run(self.mute.set(EXTENSION, True))
        run(self.mute.set(EXTENSION, False))
        self.channels[EXTENSION] = CHANNEL
        run(self.mute.call_is_up(EXTENSION))
        self.assertEqual(self.ami.actions, [])

    def test_a_call_with_nothing_held_starts_unmuted(self):
        self.channels[EXTENSION] = CHANNEL
        run(self.mute.call_is_up(EXTENSION))
        self.assertEqual(self.ami.actions, [])

    def test_a_mute_for_a_call_that_never_connected_is_not_kept_for_the_next(self):
        run(self.mute.set(EXTENSION, True))
        self.now[0] += PbxMute.KEEP_SECONDS + 1
        self.channels[EXTENSION] = CHANNEL
        run(self.mute.call_is_up(EXTENSION))
        self.assertEqual(self.ami.actions, [])

    def test_it_is_applied_once(self):
        run(self.mute.set(EXTENSION, True))
        self.channels[EXTENSION] = CHANNEL
        run(self.mute.call_is_up(EXTENSION))
        run(self.mute.call_is_up(EXTENSION))
        self.assertEqual(len(self.ami.actions), 1)


class FakeAri:
    async def tap(self, channel_id, extension):
        return True

    async def release(self, extension):
        pass


class WhichChannelIsTheirs(unittest.TestCase):
    """AMI addresses a channel by name; the watcher used to keep only its id."""

    def setUp(self):
        self.watcher = CallWatcher(FakeAri(), {EXTENSION})

    def _event(self, name):
        run(self.watcher.on_ami_event({
            "event": name,
            "channel": CHANNEL,
            "uniqueid": "1789909497.166",
            "bridgeuniqueid": "bridge-7",
        }))

    def test_the_name_is_known_while_the_call_is_up(self):
        self._event("BridgeEnter")
        self.assertEqual(self.watcher.own_names.get(EXTENSION), CHANNEL)

    def test_and_forgotten_when_it_ends(self):
        self._event("BridgeEnter")
        self._event("Hangup")
        self.assertIsNone(self.watcher.own_names.get(EXTENSION))

    def test_whoever_is_waiting_for_the_call_is_told_once_the_name_is_known(self):
        seen = []

        async def call_is_up(extension):
            seen.append((extension, self.watcher.own_names.get(extension)))

        self.watcher.on_call_up = call_is_up
        self._event("BridgeEnter")
        self.assertEqual(seen, [(EXTENSION, CHANNEL)])

    def test_a_listener_that_fails_does_not_stop_the_call_being_tapped(self):
        async def broken(extension):
            raise RuntimeError("AMI is down")

        self.watcher.on_call_up = broken
        self._event("BridgeEnter")
        self.assertEqual(self.watcher.own_names.get(EXTENSION), CHANNEL)


class WhatThePhoneSends(unittest.TestCase):
    def setUp(self):
        self.asked = []
        self.spoken = []

        async def speak(extension, text, voice=None):
            self.spoken.append(text)
            return True

        async def set_mute(extension, on):
            self.asked.append((extension, on))
            return True

        self.server = ControlServer(speak, set_mute=set_mute)

    def _send(self, payload, server=None):
        return run((server or self.server)._dispatch(
            {"method": "POST", "path": "/say", "body": json.dumps(payload)}
        ))

    def test_a_mute_is_passed_on(self):
        status, reply = self._send({"type": "mute", "from": EXTENSION, "on": True})
        self.assertEqual((status, reply), (200, {"ok": True}))
        self.assertEqual(self.asked, [(EXTENSION, True)])
        self.assertEqual(self.spoken, [])

    def test_an_unmute_is_not_mistaken_for_a_missing_value(self):
        status, _ = self._send({"type": "mute", "from": EXTENSION, "on": False})
        self.assertEqual(status, 200)
        self.assertEqual(self.asked, [(EXTENSION, False)])

    def test_a_mute_that_does_not_say_which_way_is_refused(self):
        status, _ = self._send({"type": "mute", "from": EXTENSION})
        self.assertEqual(status, 400)
        self.assertEqual(self.asked, [])

    def test_a_worker_that_cannot_mute_says_so(self):
        async def speak(extension, text, voice=None):
            return True

        status, _ = self._send(
            {"type": "mute", "from": EXTENSION, "on": True}, ControlServer(speak)
        )
        self.assertEqual(status, 400)


if __name__ == "__main__":
    unittest.main()
