# Number assignment — review only

> Historical preparation record. See [current release preparation](RELEASE-PREPARATION.md) and [deployed cloud account API](CLOUD-ACCOUNT-API.md) for subsequent work.
Accessibility accounts make outgoing calls only. All present the same public number. The proposed shared DID is **+91 80 4351 3852**, chosen from the app's previous pool; confirm that it is available and carrier-authorized before assigning it this role. Each account still needs its own authenticated internal SIP endpoint. A shared caller ID does not require shared SIP registration and does not restrict the service to one simultaneous call; trunk channel capacity determines concurrency.

Assistant accounts receive an exclusive public DID after the server verifies their Apple/Google assistant subscription with RevenueCat. Assignment runs after sign-in/onboarding, purchase or restore updates, and on return to the app when not on a call. If a purchase response is delayed or the app closes, retry from You → Calling or reopen the app. This implementation assigns existing provisioned inventory; it does not purchase new numbers from the carrier.

## Behavior implemented

- `POST /v1/line` uses the authenticated Firebase UID. The handset chooses access/assistant but cannot supply an entitlement, endpoint or public number.
- Access allocation consumes a private endpoint only. Assistant allocation requires a paid `assistant` entitlement — or the retired `assistant_plus`, which is no longer sold but still honoured — and consumes a dedicated DID as well.
- A Firestore transaction claims both resources and records the server-owned assignment. Retries reuse the same endpoint/DID. Unavailable inventory returns an explicit setup/availability message and does not invent a number.
- Trial, promotional, refunded, expired and production sandbox subscriptions do not qualify. Cancellation retains service through the paid expiration/grace period. Configure the store/paywall without a free-trial promise that conflicts with payment-before-number behavior.
- Before each assistant originate, the worker rechecks payment and uses that user's dedicated number for Caller-ID. Incoming dedicated-number routing also checks current entitlement. Verification failure blocks a new call; an existing call is not automatically cut when a subscription expires.
- Accessibility inbound routing is denied, and the app rejects incoming SIP invitations for those accounts. The shared public DID must have no route to an individual user.
- Expiration does not automatically reassign a DID to another person. Account deletion quarantines endpoint/number inventory for operator cleanup before reuse.

## Deployment preparation required

1. Audit existing `pool`/`users.extension` records and PBX routes, including any current user of 8043513852. Do not treat old client-created claims as trusted server assignments or repurpose someone else's number. Plan the migration before applying the new rules, since old app versions will no longer be able to claim lines.
2. Provision private numeric PJSIP endpoints with distinct credentials, authenticated outbound access, and the current WebRTC/caption configuration. Update `CALLASSIST_EXTENSIONS` to exactly those endpoints before enabling inventory, so new users receive captions. Per-user credential delivery and production WSS/TURN remain separate release blockers; this change still uses the existing build-time SIP password mechanism.
3. Create **admin-only** `lineInventory/{endpoint}` documents, e.g. `lineInventory/7001`, with `{"ready": true}` only after the endpoint is operational. Create enough endpoints for both account types. Do not reuse a single endpoint for all accessibility accounts.
4. Create `dedicatedNumbers/{publicNumber}` documents only for carrier-provisioned assistant DIDs, using canonical **E.164** IDs (for example `+918043513853`) and `{"ready": true}`. Inventory must contain one document per actual DID, no aliases. Exclude the shared number. Exact DID ownership/routing must be verified first; these examples are not an instruction to take an existing user's number.
5. Configure `ACCESS_CALLER_ID=+918043513852`, `REVENUECAT_SECRET_API_KEY` and the existing HTTPS account API. Leave `ALLOW_SANDBOX_NUMBERS=false` in production. Use isolated inventory/PBX for sandbox acceptance.
6. Apply the reviewed Firestore rules: clients cannot change `users.line`/`users.extension` or claim pool/inventory resources. Backend IAM is required. Deploy the worker with the new line service and build the app with `ACCOUNT_API_URL`.
7. Add the reviewed `outgoing-calls.conf` Gosub before every carrier Dial available to these endpoints. Preserve existing destination normalization and caption hooks. The guard derives the endpoint using `CHANNEL(endpoint)` and sets Caller-ID from the backend, so a handset cannot select its own public Caller-ID. No alternate unguarded outbound context may remain.
8. Route assistant DIDs through the revised `incoming-calls.conf`, passing the exact E.164 inventory key rather than an extension. Remove incoming routes for the shared DID. Disable endpoint-to-endpoint inbound shortcuts for accessibility endpoints. Confirm the trunk actually presents each authorized Caller-ID.
9. Migrate existing users using verified operator ownership records. A resource may be marked ready only when routing, registration, credential delivery and caption observation are ready. Do not enable paid inventory before those prerequisites; otherwise payment can succeed while number setup remains pending.

## Acceptance cases

Two access users call different recipients simultaneously: both recipients see the shared DID, captions/results remain separate, and calling that DID reaches neither user. An unpaid/trial assistant cannot obtain a DID. Two paid assistants receive different DIDs; retrying, restoring and using a second device preserves each assignment. Confirm incoming calls reach the dedicated owner only. Verify expiry/refund and RevenueCat outages fail closed for new calls, inventory exhaustion is visible, concurrent claims cannot share a resource, and deletion quarantines resources without immediate reassignment.

Local tests use a transaction fake to check allocation policy and read-before-write ordering; they do not replace Firestore emulator contention tests or actual carrier/device acceptance.

References: [RevenueCat customer info schema](https://www.revenuecat.com/docs/api-v1/customer-info-model) for entitlement and subscription fields; [Asterisk CHANNEL](https://docs.asterisk.org/Latest_API/API_Documentation/Dialplan_Functions/CHANNEL/) for endpoint identity; [Asterisk CURLOPT](https://docs.asterisk.org/Asterisk_20_Documentation/API_Documentation/Dialplan_Functions/CURLOPT/) for HTTP timeouts.
