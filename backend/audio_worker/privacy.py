"""Authenticated privacy operations. Served on loopback behind an HTTPS proxy.

The worker owns this API so deleting an account cancels its durable dial queue
before deleting its cloud records. Secrets and user content are never logged.
"""
from __future__ import annotations

import asyncio
import json
import logging
import os
import time
import urllib.request
import urllib.error
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

RETENTION_DAYS = {"afterCall": 0, "oneDay": 1, "sevenDays": 7, "forever": None}


def expiry_for(policy, now):
    days = RETENTION_DAYS.get(policy, 7)
    return None if days is None else now + timedelta(days=days)


def json_value(value):
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, dict):
        return {k: json_value(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [json_value(v) for v in value]
    return value


class PrivacyError(Exception):
    def __init__(self, message, status=400):
        self.status = status
        super().__init__(message)


class PrivacyStore:
    def __init__(self, cloud):
        self.cloud = cloud

    @property
    def db(self):
        if not self.cloud.available:
            raise PrivacyError("Account services are temporarily unavailable.", 503)
        return self.cloud._db

    def verify(self, token, recent=False):
        from firebase_admin import auth
        try:
            claims = auth.verify_id_token(token, app=self.cloud._app, check_revoked=True)
        except Exception:
            raise PrivacyError("Please sign in again.", 401)
        if recent and time.time() - claims.get("auth_time", 0) > 300:
            raise PrivacyError("Verify your phone number again before deleting your account.", 401)
        return claims["uid"]

    def extensions(self, uid):
        return [d.id for d in self.db.collection("pool").where("uid", "==", uid).stream()]

    def export(self, uid):
        from firebase_admin import auth
        account = auth.get_user(uid, app=self.cloud._app)
        user = self.db.collection("users").document(uid)
        return json_value({
            "account": {"uid": uid, "phone": account.phone_number,
                        "createdAtMilliseconds": account.user_metadata.creation_timestamp,
                        "lastSignInMilliseconds": account.user_metadata.last_sign_in_timestamp},
            "exportedAt": datetime.now(timezone.utc),
            "profile": user.get().to_dict() or {},
            "collections": {
                collection.id: [dict(id=d.id, data=d.to_dict()) for d in collection.stream()]
                for collection in user.collections()
            },
        })

    def set_retention(self, uid, policy):
        if policy not in RETENTION_DAYS:
            raise PrivacyError("Choose a valid retention period.")
        self.db.collection("users").document(uid).set({"retention": policy}, merge=True)
        self.prune_user(uid, policy)

    def prune_user(self, uid, policy=None, delete_all=False):
        user = self.db.collection("users").document(uid)
        if policy is None:
            policy = (user.get().to_dict() or {}).get("retention", "sevenDays")
        now = datetime.now(timezone.utc)
        for task in user.collection("tasks").stream():
            data = task.to_dict() or {}
            if not data.get("transcript"):
                continue
            # Historical records did not have a completion timestamp. Use their
            # update time once; never extend retention each time a job is read.
            created = data.get("transcriptCreatedAt") or data.get("updatedAt")
            expires = expiry_for(policy, created or now)
            if delete_all or policy == "afterCall" or (expires and expires <= now):
                task.reference.update({"transcript": [], "transcriptExpiresAt": None})
            else:
                task.reference.update({"transcriptCreatedAt": created or now,
                                       "transcriptExpiresAt": expires})

    def mark_deleting(self, uid):
        self.db.collection("accountDeletions").document(uid).set({
            "startedAt": datetime.now(timezone.utc), "status": "processing"
        }, merge=True)

    def delete_cloud_account(self, uid):
        from firebase_admin import auth
        # RevenueCat keeps a customer record separate from Firebase. Removing it
        # does not cancel billing at Apple/Google; the UI explains that first.
        key = os.environ.get("REVENUECAT_SECRET_API_KEY", "")
        if not key:
            raise PrivacyError("Account deletion needs service configuration. Please contact support.", 503)
        request = urllib.request.Request(
            "https://api.revenuecat.com/v1/subscribers/" + quote(uid, safe=""),
            method="DELETE", headers={"Authorization": "Bearer " + key})
        try:
            with urllib.request.urlopen(request, timeout=20):
                pass
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise PrivacyError("Subscription data could not be removed. Please retry.", 503)
        user = self.db.collection("users").document(uid)
        # Quarantine resources before removing ownership; an operator must clear
        # carrier routing and credentials before any subsequent reassignment.
        for collection in ("lineInventory", "dedicatedNumbers"):
            for resource in self.db.collection(collection).where("uid", "==", uid).stream():
                from firebase_admin import firestore
                resource.reference.update({"uid": firestore.DELETE_FIELD,
                    "extension": firestore.DELETE_FIELD, "ready": False, "quarantined": True})
        self._delete_tree(user)
        for extension in self.extensions(uid):
            self.db.collection("pool").document(extension).delete()
        try:
            auth.delete_user(uid, app=self.cloud._app)
        except auth.UserNotFoundError:
            pass
        # A short-lived tombstone prevents an in-flight worker write from
        # resurrecting deleted data. Configure Firestore TTL on expiresAt.
        self.db.collection("accountDeletions").document(uid).set({
            "status": "complete", "expiresAt": datetime.now(timezone.utc) + timedelta(days=7)
        })

    def _delete_tree(self, ref):
        for collection in ref.collections():
            for doc in collection.stream():
                self._delete_tree(doc.reference)
        ref.delete()

    async def sweep(self):
        while True:
            try:
                await asyncio.to_thread(self._sweep)
            except Exception:
                logging.getLogger(__name__).error("Transcript retention cleanup failed")
            await asyncio.sleep(60)

    def _sweep(self):
        from .tts import _discard_old
        _discard_old("/tmp/callcentral")
        for user in self.db.collection("users").stream():
            self.prune_user(user.id, (user.to_dict() or {}).get("retention", "sevenDays"))


class AccountApi:
    def __init__(self, store, schedule, busy, health, calls=None, lines=None,
                 answer=None):
        self.store, self.schedule = store, schedule
        self.busy, self.health, self.calls = busy, health, calls
        self.lines = lines
        # Hands an inbound assistant call to the worker, which opens the
        # AudioSocket session the dialplan is about to connect to.
        self.answer = answer
        self._locks = {}

    async def handle(self, request):
        from aiohttp import web
        if request.path == "/healthz":
            healthy = self.health()
            return web.json_response({"ready": healthy}, status=200 if healthy else 503)
        if request.path == "/internal/outgoing" and self.lines:
            if request.remote not in ("127.0.0.1", "::1"):
                return web.Response(status=403)
            try:
                line = await asyncio.to_thread(self.lines.for_call, request.query.get("extension", ""))
                return web.Response(text=line["publicNumber"])
            except Exception:
                return web.Response(status=403)
        if request.path == "/internal/incoming" and self.calls and self.lines:
            if request.remote not in ("127.0.0.1", "::1"):
                return web.Response(status=403)
            try:
                extension = await asyncio.to_thread(self.lines.incoming_extension, request.query.get("number", ""))
                caller = request.query.get("caller", "Unknown caller")
                channel = request.query.get("channel", "")
                if not channel or len(channel) > 200 or any(c in channel for c in "\r\n"):
                    return web.Response(status=400)
                call_id = await self.calls.incoming(extension, caller, channel)
                return web.Response(text=extension + "," + call_id)
            except PrivacyError as refusal:
                logging.warning("inbound ring to %s refused: %s (%s)",
                                request.query.get("number", ""), refusal, refusal.status)
                return web.Response(status=503)
            except Exception:
                logging.warning("could not route inbound call to %s",
                                request.query.get("number", ""), exc_info=True)
                return web.Response(status=503)
        if request.path == "/internal/answer" and self.answer and self.lines:
            # The assistant picks up instead of ringing a handset, so this
            # works whether or not the owner's phone is on. Loopback only, like
            # every other /internal route: the dialplan is the only caller.
            if request.remote not in ("127.0.0.1", "::1"):
                return web.Response(status=403)
            try:
                extension = await asyncio.to_thread(
                    self.lines.incoming_extension, request.query.get("number", ""))
                caller = request.query.get("caller", "Unknown caller")[:80]
                call_id = await self.answer(extension, caller)
                if not call_id:
                    logging.warning("worker declined to answer %s", request.query.get("number", ""))
                    return web.Response(status=503)
                return web.Response(text=call_id)
            except PrivacyError as refusal:
                # The dialplan only ever sees "503, hang up". The reason — no
                # active plan, number nobody owns, deletion in progress — is
                # what somebody debugging a dead number actually needs.
                logging.warning("inbound call to %s refused: %s (%s)",
                                request.query.get("number", ""), refusal, refusal.status)
                return web.Response(status=503)
            except Exception:
                logging.warning("could not answer inbound call to %s",
                                request.query.get("number", ""), exc_info=True)
                return web.Response(status=503)
        if request.path == "/internal/unassigned" and self.lines:
            # Asked only after /internal/answer has already declined, to find
            # out which kind of "no" it was. "free" is the one case where the
            # dialplan picks up and plays the invitation; anything else --
            # another person's number, a lapsed plan, an unreachable
            # Firestore, this route not existing on an older worker -- leaves
            # the response unequal to "free" and the call is dropped.
            if request.remote not in ("127.0.0.1", "::1"):
                return web.Response(status=403)
            try:
                free = await asyncio.to_thread(self.lines.unassigned,
                                               request.query.get("number", ""))
                return web.Response(text="free" if free else "taken")
            except Exception:
                logging.warning("could not tell whether %s is unsold",
                                request.query.get("number", ""), exc_info=True)
                return web.Response(status=503)
        token = request.headers.get("Authorization", "").removeprefix("Bearer ")
        try:
            uid = await asyncio.to_thread(self.store.verify, token,
                                         request.path == "/v1/account" and request.method == "DELETE")
            async with self._locks.setdefault(uid, asyncio.Lock()):
                if request.path == "/v1/line" and request.method == "POST" and self.lines:
                    data = await request.json()
                    line = await asyncio.to_thread(self.lines.assign, uid, data.get("mode"))
                    return web.json_response(line)
                if request.path == "/v1/export" and request.method == "GET":
                    result = await asyncio.to_thread(self.store.export, uid)
                    extensions = await asyncio.to_thread(self.store.extensions, uid)
                    result["scheduledCalls"] = [j for j in self.schedule.pending()
                        if j["task"].get("from") in extensions]
                    return web.json_response(result)
                if request.path == "/v1/retention" and request.method == "PUT":
                    data = await request.json()
                    await asyncio.to_thread(self.store.set_retention, uid, data.get("retention"))
                elif request.path == "/v1/transcripts" and request.method == "DELETE":
                    await asyncio.to_thread(self.store.prune_user, uid, None, True)
                elif request.path == "/v1/account" and request.method == "DELETE":
                    extensions = await asyncio.to_thread(self.store.extensions, uid)
                    if any(self.busy(e) for e in extensions):
                        raise PrivacyError("End active calls before deleting your account.", 409)
                    await asyncio.to_thread(self.store.mark_deleting, uid)
                    if any(self.busy(e) for e in extensions):
                        raise PrivacyError("A call started while deletion was being prepared. End it and retry deletion.", 409)
                    for extension in extensions:
                        self.schedule.cancel_extension(extension)
                    await asyncio.to_thread(self.store.delete_cloud_account, uid)
                elif request.path == "/v1/calls/action" and request.method == "POST" and self.calls:
                    data = await request.json()
                    await self.calls.action(uid, data)
                else:
                    raise PrivacyError("Not found.", 404)
                return web.json_response({"ok": True})
        except PrivacyError as error:
            return web.json_response({"error": str(error)}, status=error.status)
        except (ValueError, TypeError):
            return web.json_response({"error": "Invalid request."}, status=400)
        except Exception:
            return web.json_response({"error": "Could not complete the request. Please retry."}, status=503)

    async def serve(self, host="127.0.0.1", port=9094):
        from aiohttp import web
        app = web.Application(client_max_size=16384)
        app.router.add_route("*", "/{path:.*}", self.handle)
        runner = web.AppRunner(app, access_log=None)
        await runner.setup()
        try:
            await web.TCPSite(runner, host, port).start()
            await asyncio.Future()
        finally:
            await runner.cleanup()
