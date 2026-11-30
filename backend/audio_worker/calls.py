"""Notices when a CallCentral user is on a call, and taps it for captions.

AMI says a call went up; ARI attaches the snoop that copies the far end's audio
to the worker. Neither requires a change to the existing dialplan, so ordinary
calls — to a contact, to a mobile number, incoming from the trunk — are all
captioned without special-casing any of them.

It also keeps track of both channels on the call. Typed speech is whispered
into the *user's own* channel, because a whisper is heard by the snooped
channel's bridge peer — inject into the user's leg and the person they called
hears it. That is measured, not assumed: whispering into one leg of a synthetic
call put audio on the other leg at peak 0.356 and left the whispered leg
completely silent.

Only CallCentral's own extensions are tapped. The other project on this PBX,
and the desk phones, are left alone.
"""

from __future__ import annotations

import logging
import os
import re
import time
from typing import Dict, List, Optional, Set

log = logging.getLogger("audio_worker.calls")

# PJSIP/8043513852-0000001a  ->  8043513852
CHANNEL_PATTERN = re.compile(r"^PJSIP/(\d+)-")


class CallWatcher:
    """Turns AMI channel events into 'tap this call' / 'let it go'."""

    def __init__(self, ari, extensions: Set[str]) -> None:
        self._ari = ari
        self._extensions = extensions
        # channel id -> extension, for calls we are currently tapping.
        self._tapped: Dict[str, str] = {}
        # Everything in a bridge, including channels belonging to other
        # projects on this PBX — the far end of a call to a mobile number is
        # not a CallCentral extension and would otherwise be invisible here.
        self._members: Dict[str, List[str]] = {}
        self._bridge_of: Dict[str, str] = {}
        # extension -> the user's own channel, which is what typed speech is
        # whispered into.
        self.own: Dict[str, str] = {}
        # extension -> that channel's name. AMI actions address a channel by
        # name where ARI wants its id, and muting the user goes through AMI.
        self.own_names: Dict[str, str] = {}
        # extension -> the channel of the person they are talking to. Not used
        # for speech; the assistant will need to address it directly.
        self.peers: Dict[str, str] = {}
        # Told, with the extension, once a user's call is up and its channel
        # known: things asked for while it was still ringing can happen now.
        self.on_call_up = None
        self._observe = bool(os.environ.get("OBSERVE_FAR_END"))
        self._observe_until = float(os.environ.get("OBSERVE_FAR_END_UNTIL", "0"))
        # Keep identities briefly after BridgeLeave: Hangup commonly follows
        # it, after the active-call maps have already been cleared.
        self._diagnostic_legs = {}

    def _remember_leg(self, channel_id, extension, side):
        now = time.monotonic()
        self._diagnostic_legs = {
            key: value for key, value in self._diagnostic_legs.items()
            if value[2] > now
        }
        self._diagnostic_legs[channel_id] = (extension, side, now + 86400)

    def _extension_of(self, channel: Optional[str]) -> Optional[str]:
        if not channel:
            return None
        match = CHANNEL_PATTERN.match(channel)
        if not match:
            return None
        extension = match.group(1)
        return extension if extension in self._extensions else None

    async def on_ami_event(self, event: Dict[str, str]) -> None:
        name = event.get("event", "")

        # BridgeEnter means two parties are actually talking. Waiting for it
        # rather than acting on Newchannel avoids tapping a call that is still
        # ringing, or one that never gets answered.
        if name == "BridgeEnter":
            bridge_id = event.get("bridgeuniqueid") or ""
            # ARI addresses channels by unique id, not by name. AMI's Uniqueid
            # is that same id, so it is what the snoop must be attached to.
            channel_id = event.get("uniqueid") or ""
            if bridge_id and channel_id:
                members = self._members.setdefault(bridge_id, [])
                if channel_id not in members:
                    members.append(channel_id)

            extension = self._extension_of(event.get("channel"))
            if extension and channel_id and channel_id not in self._tapped:
                if await self._ari.tap(channel_id, extension):
                    self._tapped[channel_id] = extension
                    self._bridge_of[extension] = bridge_id
                    self.own[extension] = channel_id
                    self.own_names[extension] = event.get("channel") or ""
                    self._remember_leg(channel_id, extension, "app")
                    if self.on_call_up is not None:
                        try:
                            await self.on_call_up(extension)
                        except Exception:
                            log.warning("on_call_up failed for %s", extension, exc_info=True)

            for found, peer in self._find_far_ends(bridge_id):
                if self._observe and (not self._observe_until or time.time() < self._observe_until):
                    await self._ari.observe_far_end(found, peer)

        elif name in ("Hangup", "BridgeLeave"):
            channel_id = event.get("uniqueid") or ""
            bridge_id = event.get("bridgeuniqueid") or ""
            leg = self._diagnostic_legs.get(channel_id)
            if leg:
                log.info("call event=%s extension=%s side=%s id=%s cause=%s",
                         name, leg[0], leg[1], channel_id,
                         event.get("cause", "unknown"))
                if name == "Hangup":
                    self._diagnostic_legs.pop(channel_id, None)
                else:
                    self._diagnostic_legs[channel_id] = (leg[0], leg[1], time.monotonic() + 120)
            if bridge_id and channel_id and bridge_id in self._members:
                try:
                    self._members[bridge_id].remove(channel_id)
                except ValueError:
                    pass

            extension = self._tapped.pop(channel_id, None)
            if extension:
                log.info("call for %s ended; releasing the tap", extension)
                self._members.pop(self._bridge_of.pop(extension, ""), None)
                self.own.pop(extension, None)
                self.own_names.pop(extension, None)
                self.peers.pop(extension, None)
                await self._ari.release(extension)

    async def retap(self, extension: str) -> bool:
        """Taps [extension]'s call again, if it is still on one."""
        channel_id = self.own.get(extension)
        if not channel_id or self._tapped.get(channel_id) != extension:
            return False
        return await self._ari.retap(channel_id, extension)

    def _find_far_ends(self, bridge_id: str):
        """Works out who each tapped user is talking to in [bridge_id].

        Either channel can enter the bridge first, so this runs on every entry
        rather than assuming an order.
        """
        found = []
        members = self._members.get(bridge_id, [])
        for extension, bridge in self._bridge_of.items():
            if bridge != bridge_id:
                continue
            own = self.own.get(extension)
            others = [c for c in members if c != own]
            if not others:
                continue
            # The most recent arrival: on a transferred call the earlier party
            # has left, and the one still there is who the user is speaking to.
            peer = others[-1]
            if self.peers.get(extension) != peer:
                self.peers[extension] = peer
                self._remember_leg(peer, extension, "peer")
                log.info("far end of %s's call is channel %s", extension, peer)
                found.append((extension, peer))
        return found
