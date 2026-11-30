import asyncio
import json
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch

from audio_worker.privacy import AccountApi, PrivacyError, expiry_for
from audio_worker.schedule import Schedule
from audio_worker.push import IncomingCalls
from audio_worker import realtime
from audio_worker.realtime import RealtimeVoice
from audio_worker.assistant import AssistantHandler, Task


# A loop of this module's own. asyncio.get_event_loop() is deprecated and
# returns nothing once anything in the process has called asyncio.run(), which
# the API tests in test_lines.py do -- so sharing the interpreter's loop made
# these tests pass or fail on module ordering alone.
_loop = asyncio.new_event_loop()


def run(coro):
    return _loop.run_until_complete(coro)


class Retention(unittest.TestCase):
    def test_boundaries_and_unlimited(self):
        now = datetime(2026, 9, 6, tzinfo=timezone.utc)
        self.assertEqual(expiry_for('afterCall', now), now)
        self.assertEqual(expiry_for('oneDay', now), now + timedelta(days=1))
        self.assertEqual(expiry_for('sevenDays', now), now + timedelta(days=7))
        self.assertIsNone(expiry_for('forever', now))
        self.assertEqual(expiry_for('unknown', now), now + timedelta(days=7))

    def test_cancel_account_removes_only_its_jobs_and_survives_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = str(Path(tmp) / 'queue.json')
            schedule = Schedule(None, path)
            schedule.add('2026-09-07T12:00', {'id': 'a', 'from': 'one'})
            schedule.add('2026-09-07T12:00', {'id': 'b', 'from': 'two'})
            schedule.cancel_extension('one')
            restored = Schedule(None, path)
            self.assertEqual([j['task']['id'] for j in restored.pending()], ['b'])

    def test_failed_queue_write_does_not_claim_cancellation(self):
        with tempfile.TemporaryDirectory() as tmp:
            schedule = Schedule(None, str(Path(tmp) / 'queue.json'))
            schedule.add('2026-09-07T12:00', {'id': 'a', 'from': 'one'})
            with patch.object(schedule, '_save', side_effect=OSError('disk full')):
                with self.assertRaises(OSError): schedule.cancel_extension('one')
            self.assertEqual(len(schedule.pending()), 1)


class FakeRequest:
    path = '/v1/account'
    method = 'DELETE'
    headers = {'Authorization': 'Bearer valid'}


class FakeStore:
    def __init__(self): self.events = []
    def verify(self, token, recent=False):
        if token != 'valid': raise PrivacyError('Sign in again.', 401)
        self.events.append(('verify', recent))
        return 'uid'
    def extensions(self, uid): return ['one']
    def mark_deleting(self, uid): self.events.append('mark')
    def delete_cloud_account(self, uid): self.events.append('delete')


class DeletionApi(unittest.TestCase):
    def test_authentication_is_required(self):
        store = FakeStore()
        request = FakeRequest()
        request.headers = {}
        response = run(AccountApi(store, None, lambda _: False, lambda: True).handle(request))
        self.assertEqual(response.status, 401)
        self.assertEqual(store.events, [])

    def test_active_call_prevents_deletion(self):
        store = FakeStore()
        response = run(AccountApi(store, None, lambda _: True, lambda: True).handle(FakeRequest()))
        self.assertEqual(response.status, 409)
        self.assertNotIn('delete', store.events)

    def test_schedule_is_cancelled_before_cloud_and_auth_deletion(self):
        store = FakeStore()
        class Queue:
            def cancel_extension(self, e): store.events.append('cancel:' + e)
        response = run(AccountApi(store, Queue(), lambda _: False, lambda: True).handle(FakeRequest()))
        self.assertEqual(response.status, 200)
        self.assertEqual(store.events, [('verify', True), 'mark', 'cancel:one', 'delete'])

    def test_failed_cancellation_keeps_account_for_retry(self):
        store = FakeStore()
        class Queue:
            def cancel_extension(self, e): raise OSError('disk full')
        response = run(AccountApi(store, Queue(), lambda _: False, lambda: True).handle(FakeRequest()))
        self.assertEqual(response.status, 503)
        self.assertNotIn('delete', store.events)

    def test_cannot_hang_up_another_users_trunk(self):
        incoming = IncomingCalls(None, None)
        incoming.pending['id'] = {'uid': 'owner', 'channel': 'PJSIP/trunk-0001'}
        with self.assertRaises(PrivacyError):
            run(incoming.action('attacker', {'id':'id','action':'end'}))
        self.assertIn('id', incoming.pending)


class RealHangup(unittest.TestCase):
    def test_model_end_action_waits_for_queued_goodbye_audio(self):
        voice = RealtimeVoice('test', api_key='unused')
        voice._out.put_nowait(b'goodbye')
        # Queued straight onto _out, so mark that it was the assistant talking.
        # Real audio arrives as output_audio.delta, which sets this itself;
        # without it, an end_call looks like a hang-up on someone who has just
        # spoken, and since 2026-09-20 that asks for a goodbye instead.
        voice._spoke_since_them = True
        run(voice._on_event({'type':'response.done', 'response': {
            'status':'completed', 'output':[{'type':'function_call','name':'end_call'}]}}))
        self.assertFalse(voice.ready_to_end)
        self.assertEqual(run(voice.next_frame()), b'goodbye')
        # Handed to Asterisk is not heard yet: the line stays up for the tail.
        self.assertFalse(voice.ready_to_end)
        voice._last_frame_at -= realtime.END_TAIL_SECONDS + 0.1
        self.assertTrue(voice.ready_to_end)

    def test_incomplete_or_unrelated_tool_does_not_hang_up(self):
        voice = RealtimeVoice('test', api_key='unused')
        for status, name in [('cancelled','end_call'),('completed','unrelated')]:
            run(voice._on_event({'type':'response.done','response':{'status':status,
                'output':[{'type':'function_call','name':name}]}}))
            self.assertFalse(voice.end_requested)

    def test_handler_calls_real_telephony_hangup_callback(self):
        hung = []
        async def end(task): hung.append(task.channel)
        task = Task('t','123','Pass on my message','one',caller_name='Priya')
        task.channel = 'PJSIP/trunk-0001'
        handler = AssistantHandler(task, on_hangup=end)
        run(handler.hangup())
        self.assertEqual(hung, ['PJSIP/trunk-0001'])
