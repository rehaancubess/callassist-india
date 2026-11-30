"""Server-owned SIP endpoints and public-number assignments.

Inventory is provisioned by an operator, not by the handset. A private endpoint
is needed per account even when all accessibility callers present the same DID.
"""
from __future__ import annotations

import json
import os
import re
import urllib.request
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

from .privacy import PrivacyError

ENDPOINT = re.compile(r"^[0-9]{4,16}$")
NUMBER = re.compile(r"^\+[1-9][0-9]{9,14}$")


def same_number(left, right):
    def local(value):
        digits = value.lstrip("+")
        return digits[2:] if len(digits) == 12 and digits.startswith("91") else digits
    return local(left) == local(right)


# How long a number bought in a store sandbox — App Review, TestFlight, Play
# testing — stays with the tester. It is lent, not sold. Sandbox subscriptions
# lapse on their own within minutes to hours, but a number once given out is
# otherwise kept for its owner for good, so every reviewer would have taken one
# of seven real DIDs out of stock permanently. After this the number is stock
# again; asking for one later is a fresh claim.
SANDBOX_LEASE = timedelta(hours=2)


def _lapsed(resource, now):
    """True when a lent resource's time is up. Real purchases carry no lease."""
    lease = (resource or {}).get("leaseUntil")
    return lease is not None and lease <= now


# Stores whose purchases moved real money. Anything outside this list is a
# grant, a promo or a test, and must not buy a phone number.
LIVE_STORES = ("app_store", "play_store")

# RevenueCat's Test Store. A purchase there costs nobody anything — it is the
# store you use when neither Apple nor Google can sell yet — so it is accepted
# only alongside allow_sandbox, never on its own. This function is what hands
# out a real DID on a real trunk, and a free number that can dial
# internationally is somebody else's phone bill.
#
# Observed on a real Test Store purchase on 2026-09-14: the webhook reports
# store "TEST_STORE" and the v1 subscriber API lowercases it, so the comparison
# is case-folded rather than trusting either spelling.
SANDBOX_STORES = ("test_store",)


# An entitlement granted by hand in the RevenueCat dashboard rather than
# bought. RevenueCat names its product "rc_promo_<entitlement>_<duration>" and
# files no subscription against it, so a grant never looks like a purchase.
PROMO_PREFIX = "rc_promo_"


def paid_assistant(customer, now=None, allow_sandbox=False):
    """Accept a paid, unrefunded subscription, or a grant made by hand.

    A granted entitlement buys exactly what a paid one does — a real DID on a
    live trunk that can dial internationally — so it counts here only because
    the single way to create one is an operator doing it deliberately, for one
    customer, with an expiry date, in a dashboard nobody else can reach. Store
    *trials* stay refused: those arrive free with a tap and would hand a number
    to anyone who asked.
    """
    now = now or datetime.now(timezone.utc)
    stores = LIVE_STORES + (SANDBOX_STORES if allow_sandbox else ())
    subscriber = customer.get("subscriber") or {}
    # "assistant_plus" is the retired second tier — no longer sold, still
    # honoured, so anyone who bought it keeps their number.
    for name in ("assistant", "assistant_plus"):
        entitlement = (subscriber.get("entitlements") or {}).get(name) or {}
        product = str(entitlement.get("product_identifier") or "")
        if not product.startswith(PROMO_PREFIX):
            subscription = (subscriber.get("subscriptions") or {}).get(product) or {}
            if (not subscription or str(subscription.get("store") or "").lower() not in stores
                    or subscription.get("period_type") not in ("normal", "intro")
                    or subscription.get("refunded_at")
                    or (subscription.get("is_sandbox") is not False and not allow_sandbox)):
                continue
        try:
            purchased = datetime.fromisoformat(entitlement["purchase_date"].replace("Z", "+00:00"))
            dates = [datetime.fromisoformat(v.replace("Z", "+00:00")) for v in
                     (entitlement.get("expires_date"), entitlement.get("grace_period_expires_date")) if v]
            if purchased <= now and dates and max(dates) > now:
                return True
        except (KeyError, ValueError, TypeError):
            continue
    return False


class RevenueCat:
    def active(self, uid):
        """Whether [uid] may hold a number, and on what terms.

        "live" for a real or granted subscription, "sandbox" for a store test
        purchase (only while ALLOW_SANDBOX_NUMBERS is on), False otherwise.
        Both strings are truthy, so `if not active(uid)` still reads as before;
        the allocator uses the difference to lend sandbox numbers rather than
        sell them.
        """
        key = os.environ.get("REVENUECAT_SECRET_API_KEY", "")
        if not key:
            raise PrivacyError("Payment verification is not configured. Please contact support.", 503)
        request = urllib.request.Request(
            "https://api.revenuecat.com/v1/subscribers/" + quote(uid, safe=""),
            headers={"Authorization": "Bearer " + key, "Accept": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=15) as response:
                customer = json.load(response)
            if paid_assistant(customer):
                return "live"
            sandbox = os.environ.get("ALLOW_SANDBOX_NUMBERS") == "true"
            return "sandbox" if sandbox and paid_assistant(customer, allow_sandbox=True) else False
        except Exception:
            raise PrivacyError("Payment could not be verified. Please retry shortly.", 503)


class Lines:
    def __init__(self, cloud, billing=None, shared_number=None, clock=None):
        self.cloud = cloud
        self.billing = billing or RevenueCat()
        self.shared_number = shared_number if shared_number is not None else os.environ.get("ACCESS_CALLER_ID", "")
        self._clock = clock or (lambda: datetime.now(timezone.utc))

    @property
    def db(self):
        if not self.cloud.available:
            raise PrivacyError("Number assignment is temporarily unavailable.", 503)
        return self.cloud._db

    def assign(self, uid, mode):
        if mode not in ("access", "assistant"):
            raise PrivacyError("Choose a valid calling account type.")
        paid = self.billing.active(uid) if mode == "assistant" else None
        if mode == "assistant" and not paid:
            raise PrivacyError("Your dedicated number will be assigned after payment is confirmed. Restore purchases or retry shortly.", 402)
        now = self._clock()
        if mode == "access" and not NUMBER.fullmatch(self.shared_number):
            raise PrivacyError("The shared outgoing number is not configured. Please contact support.", 503)
        from firebase_admin import firestore
        # These collections contain only operator-provisioned resources. The
        # transaction rereads every selected resource before committing claims.
        endpoints = list(self.db.collection("lineInventory").stream())
        numbers = list(self.db.collection("dedicatedNumbers").stream()) if mode == "assistant" else []
        user = self.db.collection("users").document(uid)
        deletion = self.db.collection("accountDeletions").document(uid)

        @firestore.transactional
        def reserve(tx):
            if deletion.get(transaction=tx).exists:
                raise PrivacyError("Account deletion is in progress.", 409)
            profile = user.get(transaction=tx).to_dict() or {}
            old = profile.get("line") or {}
            # Legacy client-claimed assignments are deliberately not trusted.
            endpoint = self._choose(tx, endpoints, uid, old.get("extension"), ENDPOINT)
            if endpoint is None:
                raise PrivacyError("Your calling line is awaiting setup. Please contact support.", 409)
            pool_ref = self.db.collection("pool").document(endpoint.id)
            held = pool_ref.get(transaction=tx).to_dict() or {}
            if held.get("uid") not in (None, uid):
                raise PrivacyError("This line needs an operator check. Please contact support.", 409)
            number = None
            if mode == "assistant":
                candidates = [n for n in numbers if not same_number(n.id, self.shared_number)]
                number = self._choose(tx, candidates, uid, old.get("dedicatedNumber"), NUMBER, now)
                if number is None:
                    raise PrivacyError("Payment verified. Your dedicated number is awaiting availability; please retry or contact support.", 409)
            lease = None
            if number is not None and paid == "sandbox":
                current = number.reference.get(transaction=tx).to_dict() or {}
                ours = current.get("uid") == uid and current.get("leaseUntil") is not None
                # Asking again during the lease does not stretch it. Once it is
                # up, this is a fresh claim like anybody else's.
                lease = current["leaseUntil"] if ours and not _lapsed(current, now) else now + SANDBOX_LEASE
            line = {"extension": endpoint.id, "mode": mode,
                    "publicNumber": number.id if number else self.shared_number,
                    "incomingEnabled": mode == "assistant"}
            # Keep a previously paid number reserved when switching modes. Do
            # not give someone else's callers to a new subscriber automatically.
            dedicated = number.id if number else old.get("dedicatedNumber")
            if dedicated:
                line["dedicatedNumber"] = dedicated
            tx.set(endpoint.reference, {"uid": uid}, merge=True)
            tx.set(pool_ref, {"uid": uid, "managed": True}, merge=True)
            if number:
                # A real purchase writes None, which also ends any lease left
                # from testing the same account in the sandbox first.
                tx.set(number.reference,
                       {"uid": uid, "extension": endpoint.id, "leaseUntil": lease}, merge=True)
            tx.set(user, {"extension": endpoint.id, "line": line}, merge=True)
            return line
        return reserve(self.db.transaction())

    @staticmethod
    def _choose(tx, candidates, uid, existing, pattern, now=None):
        candidates = sorted(candidates, key=lambda d: (d.id != existing, d.id))
        # Reuse an owned resource before consuming new inventory, even if a
        # previous response was lost. All reads precede transaction writes.
        free, lapsed = [], []
        for candidate in candidates:
            if not pattern.fullmatch(candidate.id):
                continue
            data = candidate.reference.get(transaction=tx).to_dict() or {}
            if data.get("ready") is not True or data.get("quarantined"):
                continue
            if data.get("uid") == uid:
                return candidate
            if not data.get("uid"):
                free.append(candidate)
            elif now is not None and _lapsed(data, now):
                # A sandbox tester's time is up: stock again, but only after
                # numbers nobody has held, so a customer gets a clean one.
                lapsed.append(candidate)
        available = free + lapsed
        return available[0] if available else None

    def for_call(self, extension, *, assistant=False, incoming=False):
        if not ENDPOINT.fullmatch(extension or ""):
            raise PrivacyError("Invalid calling line.", 403)
        held = self.db.collection("pool").document(extension).get().to_dict() or {}
        uid = held.get("uid")
        if not uid or held.get("managed") is not True:
            raise PrivacyError("Your calling line needs setup.", 403)
        if self.db.collection("accountDeletions").document(uid).get().exists:
            raise PrivacyError("Account deletion is in progress.", 403)
        endpoint = self.db.collection("lineInventory").document(extension).get().to_dict() or {}
        if endpoint.get("uid") != uid or endpoint.get("ready") is not True or endpoint.get("quarantined"):
            raise PrivacyError("Calling line is not ready.", 403)
        line = (self.db.collection("users").document(uid).get().to_dict() or {}).get("line") or {}
        if line.get("extension") != extension:
            raise PrivacyError("Calling line is not assigned to this account.", 403)
        if line.get("mode") == "access":
            if assistant or incoming or not NUMBER.fullmatch(self.shared_number):
                raise PrivacyError("This shared line supports outgoing accessibility calls only.", 403)
            return {**line, "publicNumber": self.shared_number}
        if line.get("mode") != "assistant" or not self.billing.active(uid):
            raise PrivacyError("An active paid assistant subscription is required.", 402)
        number = line.get("dedicatedNumber", "")
        if not NUMBER.fullmatch(number) or same_number(number, self.shared_number):
            raise PrivacyError("Dedicated number is not ready.", 403)
        held_number = self.db.collection("dedicatedNumbers").document(number).get().to_dict() or {}
        if (held_number.get("uid") != uid or held_number.get("extension") != extension
                or held_number.get("ready") is not True or held_number.get("quarantined")):
            raise PrivacyError("Dedicated number is not ready.", 403)
        if _lapsed(held_number, self._clock()):
            raise PrivacyError("A test purchase keeps its number for two hours, and that time is up.", 403)
        return {**line, "publicNumber": number}

    def unassigned(self, number):
        """True when this DID is real inventory that nobody has bought yet.

        Three different things make an assistant number unreachable, and only
        one of them is worth greeting a caller with an invitation:

          * nobody owns it yet          -> free inventory, say so
          * the owner's plan lapsed     -> somebody else's number, stay quiet
          * Firestore or the worker is down -> an outage, stay quiet

        Collapsing those into one "not available" is what left six numbers
        ringing into nothing. Telling them apart is the whole point of this
        method, so it raises rather than returning False when it cannot read
        the inventory: an outage must not be advertised as an empty number.
        """
        if not NUMBER.fullmatch(number or "") or same_number(number, self.shared_number):
            return False
        data = self.db.collection("dedicatedNumbers").document(number).get().to_dict()
        if data is None:
            # A number in our range that the operator has not listed yet. The
            # dialplan is the only caller and only sends our own DIDs here, so
            # an absent document still means an unsold number of ours.
            return True
        # A quarantined number belonged to a deleted account. Its old callers
        # should hear nothing, not a pitch for the number their friend left.
        # A lapsed sandbox lease is stock: only a tester ever had it.
        owned = data.get("uid") and not _lapsed(data, self._clock())
        return not owned and not data.get("quarantined")

    def incoming_extension(self, number):
        if not NUMBER.fullmatch(number or "") or same_number(number, self.shared_number):
            raise PrivacyError("No incoming service on this number.", 404)
        data = self.db.collection("dedicatedNumbers").document(number).get().to_dict() or {}
        extension = data.get("extension", "")
        line = self.for_call(extension, incoming=True)
        if line["publicNumber"] != number:
            raise PrivacyError("No incoming service on this number.", 404)
        return extension
