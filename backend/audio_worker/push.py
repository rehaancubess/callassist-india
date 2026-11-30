"""Wake registered devices before Asterisk sends its SIP INVITE."""
from __future__ import annotations

import asyncio
import logging
import os
import time
import uuid

from .privacy import PrivacyError


class IncomingCalls:
    def __init__(self, cloud, ami, lines=None):
        self.cloud, self.ami = cloud, ami
        self.pending = {}
        self.lines = lines

    async def incoming(self, extension, caller, channel):
        if self.lines is None:
            raise PrivacyError("Incoming service is not configured.", 503)
        await asyncio.to_thread(self.lines.for_call, extension, incoming=True)
        uid = await asyncio.to_thread(self.cloud.owner_of, extension)
        if not uid or await asyncio.to_thread(self.deleting, uid):
            raise PrivacyError("No active account.", 404)
        if any(c["uid"] == uid and c["expiresAt"] > time.time() for c in self.pending.values()):
            raise PrivacyError("Already ringing.", 409)
        call_id = str(uuid.uuid4())
        call = {"id": call_id, "uid": uid, "caller": caller[:80],
                "channel": channel, "expiresAt": int(time.time()) + 60}
        self.pending[call_id] = call
        devices = await asyncio.to_thread(lambda: list(self.cloud._db.collection("users")
            .document(uid).collection("devices").stream()))
        # A phone that has been closed all day is reached only by this push, so
        # a failure here is the whole call failing. It used to be discarded:
        # missing APNs credentials raised, the exception went into the gather,
        # and the dialplan sat waiting for a handset nobody had woken.
        if not devices:
            logging.warning("no device to wake for %s — incoming call cannot ring", extension)
        results = await asyncio.gather(*(self.send(d, call) for d in devices),
                                       return_exceptions=True)
        for device, result in zip(devices, results):
            if isinstance(result, BaseException):
                logging.warning("could not wake device %s for %s: %s",
                                device.id, extension, result)
        return call_id

    def deleting(self, uid):
        return self.cloud._db.collection("accountDeletions").document(uid).get().exists

    async def send(self, device, call):
        data = device.to_dict() or {}
        payload = {k: call[k] for k in ("id", "uid", "caller", "expiresAt")}
        if data.get("kind") == "fcm":
            from firebase_admin import messaging
            message = messaging.Message(token=data["token"],
                data={**{k: str(v) for k, v in payload.items()}, "event": "incoming"},
                android=messaging.AndroidConfig(priority="high", ttl=60))
            try:
                await asyncio.to_thread(messaging.send, message, app=self.cloud._app)
            except messaging.UnregisteredError:
                await asyncio.to_thread(device.reference.delete)
        elif data.get("kind") == "voip":
            import httpx
            import jwt
            key_path = os.environ.get("APNS_KEY_PATH", "")
            if not key_path:
                raise RuntimeError("APNs credentials missing")
            with open(key_path) as f:
                key = f.read()
            token = jwt.encode({"iss": os.environ["APNS_TEAM_ID"], "iat": int(time.time())},
                               key, algorithm="ES256", headers={"kid": os.environ["APNS_KEY_ID"]})
            host = "api.sandbox.push.apple.com" if data.get("environment") == "sandbox" else "api.push.apple.com"
            async with httpx.AsyncClient(http2=True, timeout=10) as client:
                response = await client.post("https://" + host + "/3/device/" + data["token"],
                    headers={"authorization": "bearer " + token,
                             "apns-topic": os.environ.get("IOS_BUNDLE_ID", "com.xcelaudit.callassist") + ".voip",
                             "apns-push-type": "voip", "apns-priority": "10",
                             "apns-expiration": str(call["expiresAt"])},
                    json={"aps": {"content-available": 1}, **payload})
                if response.status_code == 410:
                    await asyncio.to_thread(device.reference.delete)
                else:
                    response.raise_for_status()

    async def action(self, uid, data):
        call = self.pending.get(str(data.get("id", "")).lower())
        if call is None:
            return  # Idempotent after the other party already hung up.
        if call["uid"] != uid:
            raise PrivacyError("Not your call.", 403)
        if data.get("action") != "end":
            raise PrivacyError("Invalid call action.")
        result = await self.ami._action("Hangup", Channel=call["channel"])
        if result.get("response", "").lower() != "success":
            raise PrivacyError("Could not end the call. Please retry.", 503)
        self.pending.pop(call["id"], None)

    async def on_event(self, event):
        if event.get("event") != "Hangup":
            return
        for call_id, call in list(self.pending.items()):
            if event.get("channel") == call["channel"]:
                self.pending.pop(call_id, None)
                # Android accepts data-only cancellation. iOS is ended by SIP
                # when present, or by CallKit's bounded timeout; do not misuse
                # a VoIP push just to send a cancellation notification.
                await self.cancel_android(call)

    async def cancel_android(self, call):
        from firebase_admin import messaging
        docs = await asyncio.to_thread(lambda: list(self.cloud._db.collection("users")
            .document(call["uid"]).collection("devices").stream()))
        for doc in docs:
            device = doc.to_dict() or {}
            if device.get("kind") == "fcm":
                try:
                    await asyncio.to_thread(messaging.send, messaging.Message(token=device["token"],
                        data={"id": call["id"], "uid": call["uid"], "event": "ended"},
                        android=messaging.AndroidConfig(priority="high", ttl=30)), app=self.cloud._app)
                except Exception:
                    pass

    async def reap(self):
        while True:
            for key, call in list(self.pending.items()):
                if call["expiresAt"] <= time.time():
                    self.pending.pop(key, None)
            await asyncio.sleep(15)
