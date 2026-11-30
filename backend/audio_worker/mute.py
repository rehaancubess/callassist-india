"""Mutes a user's microphone on the PBX instead of on their phone.

Typed speech is whispered into the far end's leg, and a whisper only rides on
audio already being written there. That audio is the user's own microphone.
When they mute in the app their phone stops sending any, nothing is written to
the far end at all, and every typed reply is synthesised, "played" and lost:
measured on 2026-09-20, a call muted throughout sent zero RTP packets towards
the carrier while three replies were spoken into it.

So the muting moves here. The phone keeps sending, Asterisk turns the
microphone down to nothing and passes the frames on, the far end hears silence,
and the whisper still has something to ride on.

Turned down, not muted: Asterisk's own mute is no use here. `MuteAudio`
(res_mutestream) looks like exactly this and was the first thing tried. In
Asterisk 20 it calls `ast_channel_suppress`, which swaps every voice frame for
a null frame — so nothing is written to the far end, precisely as if the phone
had muted itself. A capture on 2026-09-20 showed the RTP towards the carrier
stop the second `MuteAudio` went on and resume the second it came off. The
VOLUME function (func_volume) divides the samples instead and leaves the frame
in place, which is the whole point.
"""

from __future__ import annotations

import logging
import time
from typing import Callable, Dict, Optional

log = logging.getLogger("audio_worker.mute")


# Divides every 16-bit sample to zero. VOLUME treats a negative gain as a
# divisor, and 0 as "leave the audio alone", which is how it is switched off.
SILENT = "-32768"
UNTOUCHED = "0"


class PbxMute:
    # How long a mute asked for before the call connected stays worth applying.
    # Long enough for a phone to ring out; a call placed after that is a
    # different call, and starts unmuted like any other.
    KEEP_SECONDS = 90

    def __init__(
        self,
        ami,
        channel_of: Callable[[str], Optional[str]],
        clock=time.monotonic,
    ) -> None:
        self._ami = ami
        # extension -> the name of that user's own channel while on a call.
        self._channel_of = channel_of
        self._clock = clock
        # extension -> when a mute was asked for with no call to apply it to.
        self._waiting: Dict[str, float] = {}

    async def set(self, extension: str, on: bool) -> bool:
        """Mutes or unmutes [extension]'s microphone, and tells their phone.

        The phone only stops muting itself once it hears back, so a failure
        here leaves the user muted the old way rather than audible.
        """
        channel = self._channel_of(extension)
        if not channel:
            # People mute while it is still ringing. On 2026-09-20 that request
            # reached us one second before the call did and was refused, so the
            # phone stayed muted the old way and every typed reply was lost.
            if on:
                self._waiting[extension] = self._clock()
                log.info("%s muted before the call connected; holding it", extension)
            else:
                self._waiting.pop(extension, None)
            return False
        self._waiting.pop(extension, None)
        try:
            reply = await self._ami._action(
                "Setvar",
                Channel=channel,
                # RX is what Asterisk receives from the channel: their
                # microphone. What they hear (TX) is left alone.
                Variable="VOLUME(RX)",
                Value=SILENT if on else UNTOUCHED,
            )
        except Exception:
            log.warning("could not change the mute for %s", extension, exc_info=True)
            return False
        if (reply or {}).get("response", "").lower() != "success":
            log.warning(
                "the PBX would not %s %s: %s",
                "mute" if on else "unmute", extension, (reply or {}).get("message", "?"),
            )
            return False
        log.info("%s is %s on the PBX", extension, "muted" if on else "unmuted")
        try:
            await self._ami.send_caption(extension, {"type": "mute", "on": bool(on)})
        except Exception:
            # Unconfirmed, the phone keeps its own mute on. Safe, if not ideal.
            log.warning("could not tell %s about its mute", extension, exc_info=True)
        return True

    async def call_is_up(self, extension: str) -> None:
        """Applies a mute that was asked for before [extension]'s call connected."""
        asked_at = self._waiting.pop(extension, None)
        if asked_at is None or self._clock() - asked_at > self.KEEP_SECONDS:
            return
        await self.set(extension, True)
