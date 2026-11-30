import json
import unittest
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

from account_server import CloudAccountApi
from audio_worker.account_bridge import PbxCommandWorker
from audio_worker.privacy import PrivacyError


class Request:
    def __init__(self, method, path, data=None, token="valid"):
        self.method, self.path, self.data = method, path, data
        self.headers = {"Authorization": "Bearer " + token} if token else {}
    async def json(self): return self.data


class AccountTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.store = Mock()
        self.store.verify.return_value = "owner"
        self.lines = Mock()
        self.mailbox = SimpleNamespace(request=AsyncMock(return_value={"ok": True}))
        self.api = CloudAccountApi(self.store, self.lines, self.mailbox)

    async def test_no_auth_cannot_allocate_or_access_pbx(self):
        response = await self.api.handle(Request("POST", "/v1/line", {"mode": "access"}, token=None))
        self.assertEqual(response.status, 401)
        self.lines.assign.assert_not_called()
        self.mailbox.request.assert_not_awaited()

    async def test_internal_routes_never_forwarded(self):
        response = await self.api.handle(Request("GET", "/internal/outgoing"))
        self.assertEqual(response.status, 404)
        self.store.verify.assert_not_called()

    async def test_line_uses_authenticated_owner_not_request_uid(self):
        self.lines.assign.return_value = {"extension": "7001", "mode": "access"}
        self.store.db.collection.return_value.document.return_value.get.return_value.to_dict.return_value = {"password": "test-secret"}
        with patch.dict("os.environ", {"SIP_HOST": "pbx.example.com", "SIP_WEBSOCKET_URL": "wss://pbx.example.com/ws"}):
            response = await self.api.handle(Request("POST", "/v1/line", {"mode": "access", "uid": "victim"}))
        self.lines.assign.assert_called_once_with("owner", "access")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.headers["Cache-Control"], "no-store")
        self.assertEqual(json.loads(response.text)["sip"]["password"], "test-secret")

    async def test_missing_credentials_does_not_report_line_ready(self):
        self.lines.assign.return_value = {"extension": "7001"}
        self.store.db.collection.return_value.document.return_value.get.return_value.to_dict.return_value = {}
        response = await self.api.handle(Request("POST", "/v1/line", {"mode": "access"}))
        self.assertEqual(response.status, 503)

    async def test_delete_waits_for_pbx_and_requires_recent_login(self):
        events = []
        self.store.mark_deleting.side_effect = lambda uid: events.append("mark")
        async def prepare(uid, operation):
            self.assertEqual((uid, operation), ("owner", "prepare_delete"))
            events.append("pbx")
        self.mailbox.request.side_effect = prepare
        self.store.delete_cloud_account.side_effect = lambda uid: events.append("delete")
        response = await self.api.handle(Request("DELETE", "/v1/account"))
        self.store.verify.assert_called_once_with("valid", True)
        self.assertEqual(events, ["mark", "pbx", "delete"])
        self.assertEqual(response.status, 200)

    async def test_pbx_outage_prevents_false_deletion_success(self):
        self.mailbox.request.side_effect = PrivacyError("PBX unavailable", 503)
        response = await self.api.handle(Request("DELETE", "/v1/account"))
        self.assertEqual(response.status, 503)
        self.store.delete_cloud_account.assert_not_called()

    async def test_assistant_routes_are_served(self):
        # They were handled but missing from the route allowlist, so every
        # request 404'd as "Not found." before reaching its branch.
        for path, operation in (
            ("/v1/assistant/plan", "plan_request"),
            ("/v1/assistant/call", "place_call"),
        ):
            self.mailbox.request.reset_mock()
            response = await self.api.handle(
                Request("POST", path, {"request": "book a table"})
            )
            self.assertEqual(response.status, 200)
            self.assertEqual(self.mailbox.request.call_args.args[0], "owner")
            self.assertEqual(self.mailbox.request.call_args.args[1], operation)

    async def test_call_actions_use_authenticated_owner(self):
        response = await self.api.handle(Request("POST", "/v1/calls/action", {"uid": "victim", "action": "reject"}))
        self.assertEqual(self.mailbox.request.call_args.args[0], "owner")
        self.assertEqual(response.status, 200)


class PbxTests(unittest.IsolatedAsyncioTestCase):
    async def test_worker_blocks_deletion_without_tombstone(self):
        store = Mock()
        store.extensions.return_value = ["7001"]
        store.db.collection.return_value.document.return_value.get.return_value.exists = False
        schedule = Mock()
        worker = PbxCommandWorker(store, schedule, lambda e: False, None)
        with self.assertRaises(PrivacyError):
            await worker.execute("owner", "prepare_delete", {})
        schedule.cancel_extension.assert_not_called()

    async def test_worker_preserves_active_calls_and_other_users_queue(self):
        store = Mock()
        store.extensions.return_value = ["7001"]
        schedule = Mock()
        worker = PbxCommandWorker(store, schedule, lambda e: True, None)
        with self.assertRaises(PrivacyError):
            await worker.execute("owner", "prepare_delete", {})
        schedule.cancel_extension.assert_not_called()
        worker.busy = lambda e: False
        await worker.execute("owner", "prepare_delete", {})
        schedule.cancel_extension.assert_called_once_with("7001")
