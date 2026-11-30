"""Taps the far end of a live call, using Asterisk's REST Interface.

On a two-party call the audio is bridged between the caller and the callee, so
there is no channel we can simply run AudioSocket on — that would take the
channel over and end the call. Asterisk's answer is a *snoop* channel:

    snoop(spy=out) on the user's channel
        = a copy of everything being played TO the user
        = exactly what the other person is saying, and nothing the user says

The tap is strictly passive. Typed speech goes in through a *second*, separate
snoop:

    snoop(spy=in, whisper=both) on the user's own channel
        = audio played here joins what the user is sending
        = the person on the phone hears the user's typed sentence

A whisper is heard by the snooped channel's *bridge peer*, not by the channel
itself — which reads backwards until you see it measured. Whispering into one
leg of a synthetic call put the sound on the other leg at peak 0.356 and left
the whispered leg 100% silent. So the user's own leg is the one to inject into.

Keeping the two apart is the whole trick. An earlier version did spy=out and
whisper=in on one channel and bridged it with the external media, which fed the
call's own audio back into itself and broke the caller's sound outright. The
whisper snoop is never bridged and spies on nothing, so it carries no audio at
all until we play a sentence into it.

That copy is bridged to an *external media* channel, which streams it to the
same AudioSocket server that already handles extension 601. The call itself is
untouched: neither party can hear the tap, and if any of it fails the call
carries on.

    user's channel ──spy=out──► snoop ──bridge──► externalMedia ──► worker

Snooping the user rather than the far end is deliberate: it works for inbound
and outbound calls alike, and survives the far end being transferred.
"""

from __future__ import annotations

import asyncio
import base64
import json
import logging
import os
import urllib.parse
import urllib.request
from typing import Dict, Optional

log = logging.getLogger("audio_worker.ari")

STASIS_APP = "callcentral"


class Ari:
    def __init__(
        self,
        base_url: str = "http://127.0.0.1:8088",
        username: Optional[str] = None,
        password: Optional[str] = None,
        audiosocket_host: str = "127.0.0.1:9092",
    ) -> None:
        self.base_url = base_url.rstrip("/")
        self._username = username or os.environ.get("ARI_USERNAME", "backend")
        self._password = password or os.environ.get("ARI_PASSWORD", "")
        self._audiosocket_host = audiosocket_host
        self._ws = None
        self._bridges: Dict[str, list] = {}
        # (extension, leg) -> the snoop we whisper typed speech through, one
        # per leg. Made on first use, so a call where nobody types is left
        # exactly as it was.
        self._whisper: Dict[tuple, str] = {}
        # extension -> the snoop and media channels making up its tap, so they
        # can be hung up rather than left running after the call.
        self._channels: Dict[str, list] = {}
        # extension -> the caption tap's own channels and bridge, apart from
        # the observer's and the whisper's, so a dead tap can be replaced
        # without disturbing them.
        self._taps: Dict[str, dict] = {}

    @property
    def configured(self) -> bool:
        return bool(self._password)

    # --- REST ---------------------------------------------------------------

    def _request(self, method: str, path: str, **params):
        url = self.base_url + "/ari" + path
        if params:
            url += "?" + urllib.parse.urlencode(
                {k: v for k, v in params.items() if v is not None}
            )
        req = urllib.request.Request(url, method=method)
        token = base64.b64encode(
            "{}:{}".format(self._username, self._password).encode()
        ).decode()
        req.add_header("Authorization", "Basic " + token)
        with urllib.request.urlopen(req, timeout=10) as response:
            raw = response.read()
            return json.loads(raw) if raw else None

    async def _call(self, method: str, path: str, **params):
        # urllib is blocking; keep it off the event loop that is pumping audio.
        return await asyncio.get_event_loop().run_in_executor(
            None, lambda: self._request(method, path, **params)
        )

    # --- Tapping a call -----------------------------------------------------

    async def tap(self, channel_id: str, extension: str) -> bool:
        """Starts streaming the far end of [channel_id] to the worker."""
        if not self.configured:
            return False
        try:
            snoop = await self._call(
                "POST",
                "/channels/{}/snoop".format(channel_id),
                # spy=out only. whisper=in was tried for typed speech and
                # disturbed the live audio path — the caller lost both sound
                # and captions. Typed speech has its own whisper snoop per leg
                # (see speak_into), which leaves this tap purely passive.
                spy="out",
                whisper="none",
                app=STASIS_APP,
                appArgs="tap," + extension,
            )
            media = await self._call(
                "POST",
                "/channels/externalMedia",
                app=STASIS_APP,
                external_host=self._audiosocket_host,
                encapsulation="audiosocket",
                transport="tcp",
                connection_type="client",
                format="slin",
                direction="both",
                # AudioSocket identifies the stream by UUID; reuse the same
                # encoding the dialplan uses so the worker resolves the
                # extension the same way for both paths.
                data=_uuid_for(extension),
            )
        except Exception as exc:
            log.warning("could not tap channel %s: %s", channel_id, exc)
            return False

        snoop_id = snoop.get("id") if snoop else None
        media_id = media.get("id") if media else None
        if not (snoop_id and media_id):
            return False

        # Added to, never replaced: by the time a tap is put back, the
        # observer's and the whisper's channels are on this list too, and one
        # dropped from it is one never hung up.
        self._channels.setdefault(extension, []).extend([snoop_id, media_id])
        log.info(
            "tapping %s for %s (snoop %s, media %s)",
            channel_id,
            extension,
            snoop_id,
            media_id,
        )
        before = len(self._bridges.get(extension, []))
        bridged = await self._bridge(extension, [snoop_id, media_id])
        made = self._bridges.get(extension, [])[before:]
        self._taps[extension] = {"channels": [snoop_id, media_id], "bridges": made}
        return bridged

    async def retap(self, channel_id: str, extension: str) -> bool:
        """Puts back a caption tap whose stream died while the call went on.

        Asterisk kills an AudioSocket channel whose socket had nothing to read
        at the moment it looked. The call itself is untouched, so the user and
        the person they rang carry on talking with no captions and, because
        typed speech was routed by the tap, nothing they type being spoken.
        Only the dead tap's own pieces are cleared away: the observer and the
        whisper belong to the same call and are still working.
        """
        old = self._taps.pop(extension, None) or {}
        for old_id in old.get("channels", []):
            try:
                await self._call("DELETE", "/channels/{}".format(old_id))
            except Exception as exc:
                log.debug("could not hang up %s: %s", old_id, exc)
            if old_id in self._channels.get(extension, []):
                self._channels[extension].remove(old_id)
        for bridge_id in old.get("bridges", []):
            try:
                await self._call("DELETE", "/bridges/{}".format(bridge_id))
            except Exception as exc:
                log.debug("could not remove bridge %s: %s", bridge_id, exc)
            if bridge_id in self._bridges.get(extension, []):
                self._bridges[extension].remove(bridge_id)
        return await self.tap(channel_id, extension)

    async def observe_far_end(self, extension: str, channel_id: str) -> bool:
        """Streams what the *other person* is hearing to the worker.

        Required for typed speech, not just a measurement: a whisper into the
        far end's leg was only heard while this spy was attached to the same
        leg from the start of the call (tested on one call each way,
        2026-09-17). Keep OBSERVE_FAR_END on in production.

        Built as a diagnostic first. Two probes on synthetic calls said a
        whisper reaches the snooped channel's peer, and two real calls said the
        opposite; the caption tap can only ever report what the user hears, so
        it cannot tell a working injection from an acoustic echo between two
        handsets in one room. This taps the far end's leg the same way, and
        settles it with a measurement instead of an inference.
        """
        if not (self.configured and channel_id):
            return False
        try:
            snoop = await self._call(
                "POST", "/channels/{}/snoop".format(channel_id),
                spy="out", whisper="none", app=STASIS_APP,
                appArgs="observe," + extension,
            )
            media = await self._call(
                "POST", "/channels/externalMedia",
                app=STASIS_APP, external_host=self._audiosocket_host,
                encapsulation="audiosocket", transport="tcp",
                connection_type="client", format="slin", direction="both",
                # A number no real extension uses, so these captions are
                # obviously the far end's ear and not somebody's call.
                data=_uuid_for("999999999999"),
            )
        except Exception as exc:
            log.warning("could not observe the far end of %s: %s", extension, exc)
            return False

        ids = [c.get("id") for c in (snoop, media) if c and c.get("id")]
        if len(ids) != 2:
            return False
        self._channels.setdefault(extension, []).extend(ids)
        log.info("observing what the far end of %s's call hears", extension)
        return await self._bridge(extension, ids)

    async def _bridge(self, extension: str, members) -> bool:
        """Puts the snoop and the external media channel into one bridge.

        Bridging used to wait for a StasisStart event for each channel, which
        turned out to be unreliable — the tap would be created and then simply
        never carry audio. Retrying the add directly is deterministic: the only
        reason it can fail is that a channel is not in Stasis *yet*, which a
        moment's wait fixes.
        """
        try:
            bridge = await self._call("POST", "/bridges", type="mixing")
            bridge_id = bridge["id"]
        except Exception as exc:
            log.warning("could not create a bridge for %s: %s", extension, exc)
            return False

        self._bridges.setdefault(extension, []).append(bridge_id)
        for channel_id in members:
            for attempt in range(10):
                try:
                    await self._call(
                        "POST",
                        "/bridges/{}/addChannel".format(bridge_id),
                        channel=channel_id,
                    )
                    break
                except Exception as exc:
                    if attempt == 9:
                        log.warning(
                            "could not add %s to the tap bridge: %s",
                            channel_id,
                            exc,
                        )
                        return False
                    await asyncio.sleep(0.2)

        log.info("bridged the tap for %s (bridge %s)", extension, bridge_id)
        return True

    async def speak_into(
        self,
        extension: str,
        channel_id: str,
        stem: str,
        peer_channel_id: Optional[str] = None,
    ) -> bool:
        """Plays [stem] to both people on the call, one whisper per leg.

        Playing into the *bridge* was the obvious thing to try and does not
        work: ARI returns 409 for a bridge it did not create, and a normal
        two-party call is bridged by Asterisk's core. The whisper snoop is a
        channel we own, so we are allowed to play into it.

        The whisper goes into the *far end's* leg, in the write direction —
        the audio on its way to their handset. Nothing is played into the
        user's own leg: a sentence they typed and can already see on screen
        is not worth spending their earpiece on, and hearing it back was
        actively confusing.

        A whisper is mixed into frames already travelling that way and is
        silently dropped when none are, which is why the leg matters.
        Measured on 2026-09-14: whispering `both` directions into the user's
        own leg put the sentence in their earpiece and left the far end at
        peak 0.000 for the whole call.
        """
        if not (self.configured and stem):
            return False
        if not peer_channel_id:
            log.warning(
                "no far end known for %s — the sentence has nowhere to go",
                extension,
            )
            return False

        snoop_id = await self._whisper_channel(extension, peer_channel_id, "peer")
        if not snoop_id:
            return False
        return await self._play_into(extension, snoop_id, stem)

    async def _play_into(self, extension: str, snoop_id: str, stem: str) -> bool:
        # A freshly made snoop takes a moment to enter Stasis, and playing to
        # it before it does returns the same 409 as playing into a bridge we do
        # not own. Retrying is deterministic: either it arrives, or the call is
        # over and no number of attempts would help.
        for attempt in range(10):
            try:
                await self._call(
                    "POST",
                    "/channels/{}/play".format(snoop_id),
                    media="sound:" + stem,
                )
                return True
            except Exception as exc:
                if attempt < 9:
                    await asyncio.sleep(0.2)
                    continue
                # A stale snoop outlives nothing useful; drop it so the next
                # sentence builds a fresh one rather than failing the same way.
                self._forget_whisper(extension, snoop_id)
                log.warning("could not speak into %s's call: %s", extension, exc)
                return False
        return False

    def _forget_whisper(self, extension: str, snoop_id: str) -> None:
        for key, value in list(self._whisper.items()):
            if value == snoop_id and key[0] == extension:
                self._whisper.pop(key, None)

    async def _whisper_channel(self, extension: str, channel_id: str, role: str):
        """The snoop typed speech is injected through, made on first use.

        Keyed by leg: a call has one for the user and one for the person they
        are talking to, and the two must not evict each other.
        """
        existing = self._whisper.get((extension, role))
        if existing:
            return existing
        try:
            snoop = await self._call(
                "POST",
                "/channels/{}/snoop".format(channel_id),
                # spy=none: this channel listens to nothing, so there is no
                # path by which the call's own audio can loop back into it.
                # spy=in is not optional, however much it looks it: a snoop
                # with nothing to spy on never settles on an audio format, and
                # a playback into it starts and then hangs forever. Measured,
                # not assumed — spy=none and spy=out both stall, spy=in and
                # spy=both complete. Nothing reads this channel, so what it
                # spies on is simply discarded.
                spy="in",
                # out, not both: a whisper rides on frames already travelling
                # that way, so the write direction — audio on its way to this
                # leg's own handset — is the one that reaches a person. The
                # read direction was measured empty. Each leg gets its own
                # snoop rather than one leg getting both directions.
                whisper="out",
                app=STASIS_APP,
                appArgs="whisper," + extension + "," + role,
            )
        except Exception as exc:
            log.warning(
                "could not open a %s whisper channel for %s: %s",
                role, extension, exc,
            )
            return None

        snoop_id = snoop.get("id") if snoop else None
        if not snoop_id:
            return None
        self._whisper[(extension, role)] = snoop_id
        self._channels.setdefault(extension, []).append(snoop_id)
        log.info(
            "%s whisper channel for %s is %s (%s, %s)",
            role,
            extension,
            snoop_id,
            snoop.get("state"),
            snoop.get("name"),
        )
        return snoop_id

    async def release(self, extension: str) -> None:
        """Tears down everything we attached to [extension]'s call.

        Snoop and external media channels do not end with the call that made
        them; left alone they accumulate, one pair per call, until Asterisk is
        restarted. Each is hung up independently — one failure must not strand
        the others.
        """
        for channel_id in self._channels.pop(extension, []):
            try:
                await self._call("DELETE", "/channels/{}".format(channel_id))
            except Exception as exc:
                log.debug("could not hang up %s: %s", channel_id, exc)

        for bridge_id in self._bridges.pop(extension, []):
            try:
                await self._call("DELETE", "/bridges/{}".format(bridge_id))
            except Exception as exc:
                log.debug("could not remove bridge %s: %s", bridge_id, exc)

        for key in [k for k in self._whisper if k[0] == extension]:
            self._whisper.pop(key, None)
        self._taps.pop(extension, None)

    # --- Events -------------------------------------------------------------

    async def run(self) -> None:
        """Keeps the Stasis app connected, retrying if Asterisk restarts."""
        if not self.configured:
            log.warning("no ARI_PASSWORD — real calls will not be captioned")
            return
        while True:
            try:
                await self._listen()
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                log.warning("ARI events dropped (%s); retrying in 5s", exc)
            await asyncio.sleep(5)

    async def _listen(self) -> None:
        import websockets

        url = (
            self.base_url.replace("http", "ws", 1)
            + "/ari/events?"
            + urllib.parse.urlencode(
                {
                    "app": STASIS_APP,
                    "subscribeAll": "true",
                    "api_key": "{}:{}".format(self._username, self._password),
                }
            )
        )
        async with websockets.connect(url, max_size=None) as ws:
            self._ws = ws
            log.info("ARI events connected (app %s)", STASIS_APP)
            async for raw in ws:
                await self._on_event(json.loads(raw))

    async def _on_event(self, event: dict) -> None:
        kind = event.get("type")
        # Accepting a playback and performing one are different things: ARI
        # returns success for the request, and only these events say whether
        # audio was ever produced.
        if kind and kind.startswith("Playback"):
            playback = event.get("playback", {})
            log.info(
                "ari %s %s (%s)",
                kind,
                playback.get("media_uri"),
                playback.get("state"),
            )
        elif kind in ("StasisStart", "StasisEnd", "ChannelDestroyed"):
            channel = event.get("channel", {})
            log.debug("ari %s %s", kind, channel.get("name", channel.get("id")))


def _uuid_for(extension: str) -> str:
    """The AudioSocket UUID carrying an extension, matching the dialplan."""
    return "00000000-0000-0000-0000-{:0>12}".format(extension)
