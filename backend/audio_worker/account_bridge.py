"""Private Firestore mailbox between Cloud Run and the PBX.

Clients cannot read or write this collection. Only backend identities can issue
commands; no Firebase bearer tokens or SIP passwords are stored in the mailbox.
"""
from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
import uuid

from .privacy import PrivacyError, json_value


class PbxMailbox:
    def __init__(self, db):
        self.db = db

    async def request(self, uid, operation, data=None):
        ref = self.db.collection("pbxCommands").document(uuid.uuid4().hex)
        now = datetime.now(timezone.utc)
        await asyncio.to_thread(ref.set, {
            "uid": uid, "operation": operation, "data": data or {},
            "status": "pending", "deadline": now + timedelta(seconds=45),
            "expiresAt": now + timedelta(hours=1),
        })
        for _ in range(50):
            result = (await asyncio.to_thread(ref.get)).to_dict() or {}
            if result.get("status") == "done":
                return result.get("result", {})
            if result.get("status") == "failed":
                raise PrivacyError(result.get("error", "Calling service unavailable."),
                                   result.get("code", 503))
            await asyncio.sleep(1)
        raise PrivacyError("The calling server did not respond. Please retry shortly.", 503)


class PbxCommandWorker:
    def __init__(self, store, schedule, busy, calls, assistant=None):
        self.store, self.schedule, self.busy, self.calls = store, schedule, busy, calls
        # {"plan": ..., "place": ...} — reading a request into a plan, and
        # placing the call it describes. Both used to arrive as SIP MESSAGE
        # over the handset's own registration, which tied a backend action to
        # whether a phone happened to be online.
        self.assistant = assistant or {}

    async def execute(self, uid, operation, data):
        if not isinstance(uid, str) or not uid:
            raise PrivacyError("Invalid account.", 400)
        extensions = await asyncio.to_thread(self.store.extensions, uid)
        if operation == "export_schedule":
            return {"scheduledCalls": json_value([j for j in self.schedule.pending()
                    if j["task"].get("from") in extensions])}
        if operation == "prepare_delete":
            # Cloud Run writes the deletion tombstone first, preventing new
            # calls before the PBX checks existing calls and cancels its queue.
            marker = await asyncio.to_thread(
                self.store.db.collection("accountDeletions").document(uid).get)
            if not marker.exists:
                raise PrivacyError("Deletion was not authorized.", 403)
            if any(self.busy(e) for e in extensions):
                raise PrivacyError("End active calls before deleting your account.", 409)
            for extension in extensions:
                self.schedule.cancel_extension(extension)
            return {"ok": True}
        if operation == "call_action":
            await self.calls.action(uid, data)
            return {"ok": True}
        if operation == "plan_request" and self.assistant.get("plan"):
            plan = await self.assistant["plan"](data)
            if not plan:
                raise PrivacyError("We could not read that request. Try rewording it.", 422)
            return {"plan": json_value(plan)}
        if operation == "place_call" and self.assistant.get("place"):
            # The extension comes from the verified uid, never from the
            # request: whoever is signed in can only ever call on their own
            # line. start_task re-checks the paid entitlement.
            if not extensions:
                raise PrivacyError("Your calling line needs setup.", 403)
            task_id = await self.assistant["place"](extensions[0], data)
            if not task_id:
                # worker.log carries the specific refusal; this is what the
                # caller is allowed to be told.
                raise PrivacyError(
                    "Could not place that call. Check the number, and that your "
                    "assistant plan is active.", 400)
            return {"id": task_id}
        raise PrivacyError("Unsupported calling operation.", 400)

    def claim(self, ref):
        from firebase_admin import firestore
        @firestore.transactional
        def take(tx):
            data = ref.get(transaction=tx).to_dict() or {}
            if data.get("status") != "pending":
                return None
            if data.get("deadline", datetime.min.replace(tzinfo=timezone.utc)) < datetime.now(timezone.utc):
                tx.update(ref, {"status": "failed", "error": "Calling request expired. Please retry.", "code": 503})
                return None
            tx.update(ref, {"status": "processing"})
            return data
        return take(self.store.db.transaction())

    async def run(self):
        from google.cloud.firestore_v1.base_query import FieldFilter
        loop = asyncio.get_running_loop()
        queue = asyncio.Queue()
        def changed(docs, changes, read_time):
            for change in changes:
                if change.type.name in ("ADDED", "MODIFIED"):
                    loop.call_soon_threadsafe(queue.put_nowait, change.document.reference)
        watch = self.store.db.collection("pbxCommands").where(
            filter=FieldFilter("status", "==", "pending")).on_snapshot(changed)
        try:
            while True:
                ref = await queue.get()
                try:
                    command = await asyncio.to_thread(self.claim, ref)
                    if not command:
                        continue
                    try:
                        result = await self.execute(command["uid"], command["operation"], command.get("data", {}))
                        outcome = {"status": "done", "result": result}
                    except PrivacyError as error:
                        outcome = {"status": "failed", "error": str(error), "code": error.status}
                    except Exception:
                        outcome = {"status": "failed", "error": "Calling operation failed. Please retry.", "code": 503}
                    await asyncio.to_thread(ref.update, outcome)
                except Exception:
                    # Do not print requests or account data to logs.
                    import logging
                    logging.getLogger(__name__).error("PBX mailbox processing failed")
                finally:
                    queue.task_done()
        finally:
            watch.unsubscribe()
