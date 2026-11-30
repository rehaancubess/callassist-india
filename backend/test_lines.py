"""Resource and payment policy tests. Firestore/PBX integration is a release gate."""
import copy
import io
import json
import os
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, Mock, patch

from audio_worker.lines import Lines, RevenueCat, paid_assistant
from audio_worker.privacy import PrivacyError

NOW = datetime(2026, 9, 6, tzinfo=timezone.utc)
SHARED = '+918043513852'
DID = '+918043513853'


def customer(**changes):
    sub = dict(store='app_store', period_type='normal', is_sandbox=False, refunded_at=None)
    sub.update(changes)
    return {'subscriber': {'entitlements': {'assistant': {
        'product_identifier': 'monthly', 'purchase_date': '2026-09-01T00:00:00Z',
        'expires_date': '2026-10-01T00:00:00Z'}}, 'subscriptions': {'monthly': sub}}}


def granted(**changes):
    """A month handed out in the RevenueCat dashboard: no subscription at all."""
    entitlement = dict(product_identifier='rc_promo_assistant_monthly',
                       purchase_date='2026-09-01T00:00:00Z',
                       expires_date='2026-10-01T00:00:00Z')
    entitlement.update(changes)
    return {'subscriber': {'entitlements': {'assistant': entitlement},
                           'subscriptions': {}}}


class GrantedAccess(unittest.TestCase):
    """One account may be given a month by hand; everybody else pays.

    A grant is worth a real DID on a live trunk, so it counts only because an
    operator has to create it deliberately, per customer, with an expiry.
    """

    def test_a_granted_month_counts(self):
        self.assertTrue(paid_assistant(granted(), NOW))

    def test_a_grant_that_has_run_out_does_not(self):
        self.assertFalse(
            paid_assistant(granted(expires_date='2026-09-05T00:00:00Z'), NOW)
        )

    def test_a_grant_starting_later_does_not(self):
        self.assertFalse(
            paid_assistant(granted(purchase_date='2026-09-20T00:00:00Z'), NOW)
        )

    def test_a_store_trial_is_still_refused(self):
        # Trials arrive free with a tap, so they would hand a number to anyone.
        self.assertFalse(paid_assistant(customer(period_type='trial'), NOW))

    def test_an_entitlement_naming_a_product_nobody_bought_is_refused(self):
        # Not a grant and not a purchase: no subscription to back it up.
        self.assertFalse(paid_assistant(granted(product_identifier='monthly'), NOW))


class Payment(unittest.TestCase):
    def test_paid_subscription_and_cancelled_but_still_paid_period(self):
        self.assertTrue(paid_assistant(customer(), NOW))
        self.assertTrue(paid_assistant(customer(unsubscribe_detected_at='2026-09-05T00:00:00Z'), NOW))

    def test_trials_refunds_promotions_and_sandbox_do_not_allocate(self):
        for change in ({'period_type': 'trial'}, {'refunded_at': '2026-09-05T00:00:00Z'},
                       {'store': 'promotional'}, {'is_sandbox': True}, {'is_sandbox': None}):
            self.assertFalse(paid_assistant(customer(**change), NOW), change)
        self.assertTrue(paid_assistant(customer(is_sandbox=True), NOW, allow_sandbox=True))

    def test_the_test_store_buys_a_number_only_when_sandbox_is_allowed(self):
        # A Test Store purchase costs nobody anything, so on its own it must
        # not earn a real DID on a real trunk.
        test_store = dict(store='test_store', is_sandbox=True)
        self.assertFalse(paid_assistant(customer(**test_store), NOW))
        self.assertTrue(paid_assistant(customer(**test_store), NOW, allow_sandbox=True))

    def test_the_store_name_is_matched_whatever_its_case(self):
        # The webhook reports TEST_STORE and the subscriber API lowercases it;
        # neither spelling should decide whether someone gets a phone line.
        for spelling in ('TEST_STORE', 'Test_Store', 'test_store'):
            self.assertTrue(
                paid_assistant(customer(store=spelling, is_sandbox=True), NOW,
                               allow_sandbox=True), spelling)
        for spelling in ('APP_STORE', 'app_store'):
            self.assertTrue(paid_assistant(customer(store=spelling), NOW), spelling)

    def test_allowing_sandbox_does_not_admit_any_other_store(self):
        for store in ('promotional', 'stripe', 'rc_billing', '', None):
            self.assertFalse(
                paid_assistant(customer(store=store, is_sandbox=True), NOW,
                               allow_sandbox=True), store)

    def test_expired_missing_and_malformed_entitlements(self):
        data = customer()
        entitlement = data['subscriber']['entitlements']['assistant']
        for date in ('2026-09-06T00:00:00Z', 'nonsense', None):
            entitlement['expires_date'] = date
            self.assertFalse(paid_assistant(data, NOW))
        self.assertFalse(paid_assistant({}, NOW))

    def test_grace_period_and_assistant_plus(self):
        data = customer()
        ent = data['subscriber']['entitlements'].pop('assistant')
        ent.update(expires_date='2026-09-05T00:00:00Z', grace_period_expires_date='2026-09-07T00:00:00Z')
        data['subscriber']['entitlements']['assistant_plus'] = ent
        self.assertTrue(paid_assistant(data, NOW))


class Snapshot:
    def __init__(self, ref):
        self.reference, self.id = ref, ref.id
        self.data = copy.deepcopy(ref.db.data.get(ref.path))
        self.exists = self.data is not None
    def to_dict(self): return self.data


class Ref:
    def __init__(self, db, path): self.db, self.path, self.id = db, path, path.split('/')[-1]
    def get(self, transaction=None):
        if transaction:
            assert not transaction.writes, 'Firestore requires all reads before writes'
        return Snapshot(self)


class Collection:
    def __init__(self, db, name): self.db, self.name = db, name
    def document(self, name): return Ref(self.db, self.name + '/' + name)
    def stream(self):
        return [Snapshot(Ref(self.db, key)) for key in list(self.db.data) if key.startswith(self.name + '/')]


class Tx:
    def __init__(self, db): self.db, self.writes = db, []
    def set(self, ref, value, merge=False): self.writes.append((ref.path, value, merge))
    def commit(self):
        for path, value, merge in self.writes:
            self.db.data[path] = {**(self.db.data.get(path, {}) if merge else {}), **value}


class DB:
    def __init__(self): self.data = {}
    def collection(self, name): return Collection(self, name)
    def transaction(self): return Tx(self)


def transactional(fn):
    def run(tx):
        result = fn(tx)
        tx.commit()
        return result
    return run


class Assignment(unittest.TestCase):
    def setUp(self):
        self.db = DB()
        self.db.data = {'lineInventory/7001': {'ready': True},
                        'lineInventory/7002': {'ready': True},
                        'dedicatedNumbers/' + DID: {'ready': True},
                        'dedicatedNumbers/' + SHARED: {'ready': True}}
        self.billing = Mock()
        self.billing.active.return_value = True
        self.lines = Lines(SimpleNamespace(available=True, _db=self.db), self.billing, SHARED)
        self.patch = patch('firebase_admin.firestore.transactional', transactional)
        self.patch.start()
        self.addCleanup(self.patch.stop)

    def test_access_users_share_public_number_not_sip_endpoint(self):
        a, b = self.lines.assign('alice', 'access'), self.lines.assign('bob', 'access')
        self.assertEqual(a['publicNumber'], b['publicNumber'])
        self.assertNotEqual(a['extension'], b['extension'])
        self.assertFalse(a['incomingEnabled'])
        self.billing.active.assert_not_called()
        self.assertNotIn('uid', self.db.data['dedicatedNumbers/' + DID])

    def test_unpaid_assistant_cannot_claim_any_resource(self):
        self.billing.active.return_value = False
        before = copy.deepcopy(self.db.data)
        with self.assertRaises(PrivacyError) as error: self.lines.assign('alice', 'assistant')
        self.assertEqual(error.exception.status, 402)
        self.assertEqual(self.db.data, before)

    def test_assignment_is_idempotent_and_number_exclusive(self):
        first = self.lines.assign('alice', 'assistant')
        self.assertEqual(first['publicNumber'], DID)
        self.assertEqual(first, self.lines.assign('alice', 'assistant'))
        with self.assertRaises(PrivacyError): self.lines.assign('bob', 'assistant')
        self.assertNotIn('users/bob', self.db.data)
        self.assertNotIn('pool/7002', self.db.data)

    def test_upgrade_preserves_endpoint_and_downgrade_reserves_number(self):
        access = self.lines.assign('alice', 'access')
        paid = self.lines.assign('alice', 'assistant')
        self.assertEqual(access['extension'], paid['extension'])
        self.lines.assign('alice', 'access')
        with self.assertRaises(PrivacyError): self.lines.incoming_extension(DID)
        self.assertEqual(self.lines.assign('alice', 'assistant')['publicNumber'], DID)

    def test_access_rejects_incoming_and_assistant_execution(self):
        line = self.lines.assign('alice', 'access')
        self.assertEqual(self.lines.for_call(line['extension'])['publicNumber'], SHARED)
        for flags in ({'incoming': True}, {'assistant': True}):
            with self.assertRaises(PrivacyError): self.lines.for_call(line['extension'], **flags)
        for number in (SHARED, '8043513852'):
            with self.assertRaises(PrivacyError): self.lines.incoming_extension(number)

    def test_expired_payment_blocks_existing_number_calls_without_reassignment(self):
        line = self.lines.assign('alice', 'assistant')
        self.assertEqual(self.lines.incoming_extension(DID), line['extension'])
        self.billing.active.return_value = False
        with self.assertRaises(PrivacyError): self.lines.for_call(line['extension'], assistant=True)
        with self.assertRaises(PrivacyError): self.lines.incoming_extension(DID)
        self.assertEqual(self.db.data['dedicatedNumbers/' + DID]['uid'], 'alice')

    def test_deleting_account_or_quarantined_resource_cannot_call(self):
        line = self.lines.assign('alice', 'assistant')
        self.db.data['accountDeletions/alice'] = {'status': 'processing'}
        with self.assertRaises(PrivacyError): self.lines.assign('alice', 'assistant')
        with self.assertRaises(PrivacyError): self.lines.for_call(line['extension'])
        del self.db.data['accountDeletions/alice']
        self.db.data['lineInventory/' + line['extension']]['quarantined'] = True
        with self.assertRaises(PrivacyError): self.lines.for_call(line['extension'])

    def test_legacy_client_claim_and_fake_profile_do_not_grant_calls(self):
        self.db.data['users/alice'] = {'extension': '7001', 'plan': 'assistantPlus'}
        self.db.data['pool/7001'] = {'uid': 'alice'}
        with self.assertRaises(PrivacyError): self.lines.for_call('7001', assistant=True)

    def test_inventory_exhaustion_does_not_allocate_fake_number(self):
        self.db.data['lineInventory/7001']['ready'] = False
        self.db.data['lineInventory/7002']['uid'] = 'someone_else'
        with self.assertRaises(PrivacyError): self.lines.assign('alice', 'access')
        self.assertNotIn('users/alice', self.db.data)

    def test_shared_number_in_another_format_cannot_be_dedicated(self):
        del self.db.data['dedicatedNumbers/' + DID]
        self.db.data['dedicatedNumbers/8043513852'] = {'ready': True}
        with self.assertRaises(PrivacyError): self.lines.assign('alice', 'assistant')

    def test_stale_inventory_snapshot_cannot_take_another_users_resource(self):
        candidates = self.db.collection('lineInventory').stream()
        self.db.data['lineInventory/7001']['uid'] = 'bob'
        from audio_worker.lines import ENDPOINT
        chosen = self.lines._choose(self.db.transaction(), candidates, 'alice', None, ENDPOINT)
        self.assertEqual(chosen.id, '7002')

class UnsoldNumbers(unittest.TestCase):
    """An unreachable number has three causes; only one may be advertised."""

    def setUp(self):
        self.db = DB()
        self.db.data = {'dedicatedNumbers/' + DID: {'ready': True, 'uid': 'owner'},
                        'dedicatedNumbers/+918043513854': {'ready': True},
                        'dedicatedNumbers/+918043513855': {'quarantined': True},
                        'dedicatedNumbers/' + SHARED: {'ready': True}}
        self.lines = Lines(SimpleNamespace(available=True, _db=self.db), Mock(), SHARED)

    def test_only_stock_nobody_owns_is_offered(self):
        self.assertTrue(self.lines.unassigned('+918043513854'))
        # Not listed at all: still ours, still unsold.
        self.assertTrue(self.lines.unassigned('+918043513859'))

    def test_someone_elses_number_is_never_offered(self):
        # Owned, and owned-but-quarantined after a deletion. A lapsed plan is
        # the same document with a uid, so it is covered by the first case.
        self.assertFalse(self.lines.unassigned(DID))
        self.assertFalse(self.lines.unassigned('+918043513855'))

    def test_the_shared_accessibility_number_is_not_for_sale(self):
        self.assertFalse(self.lines.unassigned(SHARED))
        self.assertFalse(self.lines.unassigned('918043513852'))
        self.assertFalse(self.lines.unassigned(''))

    def test_an_outage_is_not_mistaken_for_free_stock(self):
        # Returning False here would hang up, which is survivable. Returning
        # True would answer every number on the trunk with an advert.
        offline = Lines(SimpleNamespace(available=False, _db=None), Mock(), SHARED)
        with self.assertRaises(PrivacyError):
            offline.unassigned('+918043513854')


class LineApi(unittest.TestCase):
    def request(self, path='/v1/line', remote='127.0.0.1', body=None):
        async def read(): return body or {'mode': 'assistant', 'uid': 'attacker', 'publicNumber': DID}
        return SimpleNamespace(path=path, method='POST', remote=remote,
            headers={'Authorization': 'Bearer valid'}, json=read,
            query={'extension': '7001', 'number': DID})

    def run_api(self, request, lines):
        import asyncio
        from audio_worker.privacy import AccountApi
        store = Mock()
        store.verify.return_value = 'authenticated-owner'
        api = AccountApi(store, None, lambda _: False, lambda: True, lines=lines)
        return asyncio.run(api.handle(request))

    def test_line_allocation_uses_authenticated_uid_not_body(self):
        lines = Mock()
        lines.assign.return_value = {'extension': '7001', 'publicNumber': DID}
        response = self.run_api(self.request(), lines)
        self.assertEqual(response.status, 200)
        lines.assign.assert_called_once_with('authenticated-owner', 'assistant')

    def test_payment_error_is_returned_without_success(self):
        lines = Mock()
        lines.assign.side_effect = PrivacyError('Payment pending', 402)
        self.assertEqual(self.run_api(self.request(), lines).status, 402)

    def test_internal_route_is_not_available_to_remote_clients(self):
        lines = Mock()
        response = self.run_api(self.request('/internal/outgoing', '203.0.113.1'), lines)
        self.assertEqual(response.status, 403)
        lines.for_call.assert_not_called()

    def test_unsold_check_answers_the_dialplan_in_the_two_words_it_tests(self):
        for free, expected in ((True, 'free'), (False, 'taken')):
            lines = Mock()
            lines.unassigned.return_value = free
            response = self.run_api(self.request('/internal/unassigned'), lines)
            self.assertEqual(response.status, 200)
            self.assertEqual(response.text, expected)

    def test_unsold_check_is_loopback_only_and_silent_when_it_cannot_read(self):
        lines = Mock()
        self.assertEqual(
            self.run_api(self.request('/internal/unassigned', '203.0.113.1'), lines).status, 403)
        lines.unassigned.assert_not_called()
        # Anything other than "free" hangs the call up, so an outage cannot
        # turn into an advert on somebody's working number.
        lines.unassigned.side_effect = PrivacyError('Firestore is down', 503)
        self.assertEqual(self.run_api(self.request('/internal/unassigned'), lines).status, 503)


class SandboxLease(unittest.TestCase):
    """A number bought in a store sandbox is lent for two hours, then stock.

    App Review, TestFlight and Play testers all pay in the sandbox, and there
    are seven real assistant numbers. Before this, every tester kept one for
    good: a number once given out is otherwise never taken back.
    """
    OTHER = '+918043513854'

    def setUp(self):
        self.db = DB()
        self.db.data = {'lineInventory/7001': {'ready': True},
                        'lineInventory/7002': {'ready': True},
                        'dedicatedNumbers/' + DID: {'ready': True}}
        self.paid = {'tester': 'sandbox', 'customer': 'live'}
        billing = Mock()
        billing.active.side_effect = lambda uid: self.paid.get(uid, False)
        self.now = [NOW]
        self.lines = Lines(SimpleNamespace(available=True, _db=self.db), billing, SHARED,
                           clock=lambda: self.now[0])
        self.patch = patch('firebase_admin.firestore.transactional', transactional)
        self.patch.start()
        self.addCleanup(self.patch.stop)

    def later(self, **delta):
        self.now[0] += timedelta(**delta)

    def number(self, did=DID):
        return self.db.data['dedicatedNumbers/' + did]

    def test_a_tester_gets_the_number_for_two_hours(self):
        line = self.lines.assign('tester', 'assistant')
        self.assertEqual(line['publicNumber'], DID)
        self.assertEqual(self.number()['leaseUntil'], NOW + timedelta(hours=2))
        self.assertEqual(self.lines.for_call(line['extension'], assistant=True)['publicNumber'], DID)
        # While it is lent, nobody else can have it.
        with self.assertRaises(PrivacyError): self.lines.assign('customer', 'assistant')

    def test_after_two_hours_the_next_customer_gets_it(self):
        tester = self.lines.assign('tester', 'assistant')
        self.later(hours=2)
        customer = self.lines.assign('customer', 'assistant')
        self.assertEqual(customer['publicNumber'], DID)
        self.assertEqual(self.number()['uid'], 'customer')
        self.assertIsNone(self.number()['leaseUntil'])
        # The tester is cut off both ways; calls to the number reach the customer.
        with self.assertRaises(PrivacyError): self.lines.for_call(tester['extension'], assistant=True)
        self.assertEqual(self.lines.incoming_extension(DID), customer['extension'])

    def test_a_lapsed_number_stops_working_even_if_nobody_takes_it(self):
        line = self.lines.assign('tester', 'assistant')
        self.later(hours=2, minutes=1)
        with self.assertRaises(PrivacyError): self.lines.for_call(line['extension'], assistant=True)
        with self.assertRaises(PrivacyError): self.lines.incoming_extension(DID)

    def test_asking_again_during_the_lease_does_not_stretch_it(self):
        # The app asks for its line on every launch.
        self.lines.assign('tester', 'assistant')
        self.later(hours=1)
        self.lines.assign('tester', 'assistant')
        self.assertEqual(self.number()['leaseUntil'], NOW + timedelta(hours=2))

    def test_asking_after_it_lapsed_is_a_fresh_claim(self):
        self.lines.assign('tester', 'assistant')
        self.later(hours=3)
        self.lines.assign('tester', 'assistant')
        self.assertEqual(self.number()['leaseUntil'], NOW + timedelta(hours=5))

    def test_a_real_purchase_is_never_on_a_clock(self):
        line = self.lines.assign('customer', 'assistant')
        self.assertIsNone(self.number()['leaseUntil'])
        self.later(days=30)
        self.assertEqual(self.lines.for_call(line['extension'], assistant=True)['publicNumber'], DID)
        with self.assertRaises(PrivacyError): self.lines.assign('tester', 'assistant')

    def test_paying_for_real_after_testing_ends_the_lease(self):
        self.lines.assign('tester', 'assistant')
        self.paid['tester'] = 'live'
        self.lines.assign('tester', 'assistant')
        self.assertIsNone(self.number()['leaseUntil'])
        self.later(days=1)
        with self.assertRaises(PrivacyError): self.lines.assign('customer', 'assistant')

    def test_untouched_stock_goes_out_before_a_lapsed_lease(self):
        self.db.data['dedicatedNumbers/' + self.OTHER] = {'ready': True}
        self.assertEqual(self.lines.assign('tester', 'assistant')['publicNumber'], DID)
        self.later(hours=3)
        self.assertEqual(self.lines.assign('customer', 'assistant')['publicNumber'], self.OTHER)

    def test_callers_to_a_lapsed_test_number_hear_the_invitation(self):
        self.lines.assign('tester', 'assistant')
        self.assertFalse(self.lines.unassigned(DID))
        self.later(hours=2)
        self.assertTrue(self.lines.unassigned(DID))


class WhatKindOfPayment(unittest.TestCase):
    """The allocator needs to tell a test purchase from a real one."""

    def active(self, record, sandbox_allowed):
        env = {'REVENUECAT_SECRET_API_KEY': 'key'}
        if sandbox_allowed:
            env['ALLOW_SANDBOX_NUMBERS'] = 'true'
        response = MagicMock()
        response.__enter__.return_value = io.BytesIO(json.dumps(record).encode())
        # The sample subscriptions run 1 Sep to 1 Oct 2026; pin the clock
        # inside them so these tests do not start failing in October.
        with patch.dict(os.environ, env, clear=True), \
                patch('urllib.request.urlopen', return_value=response), \
                patch('audio_worker.lines.datetime') as clock:
            clock.now.return_value = NOW
            clock.fromisoformat = datetime.fromisoformat
            return RevenueCat().active('uid')

    def test_money_and_grants_are_live(self):
        self.assertEqual(self.active(customer(), sandbox_allowed=True), 'live')
        self.assertEqual(self.active(granted(), sandbox_allowed=False), 'live')

    def test_a_sandbox_purchase_counts_only_while_allowed(self):
        self.assertEqual(self.active(customer(is_sandbox=True), sandbox_allowed=True), 'sandbox')
        self.assertIs(self.active(customer(is_sandbox=True), sandbox_allowed=False), False)

    def test_nothing_is_false(self):
        self.assertIs(self.active({'subscriber': {}}, sandbox_allowed=True), False)
