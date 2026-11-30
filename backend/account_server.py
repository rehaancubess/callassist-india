"""Cloud Run account API. Uses the service's identity, never a bundled key."""
import asyncio
import os
from types import SimpleNamespace

from aiohttp import web
import firebase_admin
from firebase_admin import firestore

from audio_worker.account_bridge import PbxMailbox
from audio_worker.lines import Lines
from audio_worker.privacy import PrivacyError, PrivacyStore


class CloudAccountApi:
    def __init__(self, store, lines, mailbox):
        self.store, self.lines, self.mailbox = store, lines, mailbox

    async def handle(self, request):
        if request.path in ("/healthz", "/v1/health") and request.method == "GET":
            return web.json_response({"ready": True})
        routes = {("POST", "/v1/line"), ("GET", "/v1/export"),
                  ("PUT", "/v1/retention"), ("DELETE", "/v1/transcripts"),
                  ("DELETE", "/v1/account"), ("POST", "/v1/calls/action"),
                  ("POST", "/v1/assistant/plan"), ("POST", "/v1/assistant/call")}
        if (request.method, request.path) not in routes:
            return web.json_response({"error": "Not found."}, status=404)
        try:
            header = request.headers.get("Authorization", "")
            if not header.startswith("Bearer "):
                raise PrivacyError("Please sign in again.", 401)
            deleting = request.method == "DELETE" and request.path == "/v1/account"
            uid = await asyncio.to_thread(self.store.verify, header[7:], deleting)
            data = await request.json() if request.method in ("POST", "PUT") else {}
            if not isinstance(data, dict):
                raise PrivacyError("Invalid request.")
            if request.path == "/v1/line":
                result = await asyncio.to_thread(self.lines.assign, uid, data.get("mode"))
                secret = (await asyncio.to_thread(self.store.db.collection("sipCredentials")
                          .document(result["extension"]).get)).to_dict() or {}
                if not secret.get("password"):
                    raise PrivacyError("Your calling credentials are awaiting setup. Please contact support.", 503)
                result["sip"] = {"password": secret["password"],
                    "host": os.environ["SIP_HOST"], "webSocketUrl": os.environ["SIP_WEBSOCKET_URL"]}
            elif request.path == "/v1/export":
                result = await asyncio.to_thread(self.store.export, uid)
                result.update(await self.mailbox.request(uid, "export_schedule"))
            elif request.path == "/v1/assistant/plan":
                # Reading a request into a plan. Nothing is dialled here — the
                # plan goes back for the user to confirm, because a misheard
                # name paired with a confident number is a stranger's phone
                # ringing.
                result = await self.mailbox.request(uid, "plan_request", data)
            elif request.path == "/v1/assistant/call":
                result = await self.mailbox.request(uid, "place_call", data)
            elif request.path == "/v1/retention":
                await asyncio.to_thread(self.store.set_retention, uid, data.get("retention"))
                result = {"ok": True}
            elif request.path == "/v1/transcripts":
                await asyncio.to_thread(self.store.prune_user, uid, None, True)
                result = {"ok": True}
            elif deleting:
                await asyncio.to_thread(self.store.mark_deleting, uid)
                await self.mailbox.request(uid, "prepare_delete")
                await asyncio.to_thread(self.store.delete_cloud_account, uid)
                result = {"ok": True}
            else:
                result = await self.mailbox.request(uid, "call_action", data)
            return web.json_response(result, headers={"Cache-Control": "no-store"})
        except PrivacyError as error:
            return web.json_response({"error": str(error)}, status=error.status,
                                     headers={"Cache-Control": "no-store"})
        except (ValueError, TypeError):
            return web.json_response({"error": "Invalid request."}, status=400)
        except Exception:
            return web.json_response({"error": "Account services are temporarily unavailable. Please retry."}, status=503)


def create_app():
    app = firebase_admin.initialize_app()
    cloud = SimpleNamespace(_app=app, _db=firestore.client(app), available=True)
    handler = CloudAccountApi(PrivacyStore(cloud), Lines(cloud), PbxMailbox(cloud._db))
    server = web.Application(client_max_size=16384)
    server.router.add_route("*", "/{path:.*}", handler.handle)
    return server


if __name__ == "__main__":
    web.run_app(create_app(), host="0.0.0.0", port=int(os.environ.get("PORT", "8080")),
                access_log=None, print=None)
