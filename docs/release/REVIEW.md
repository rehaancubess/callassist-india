# CallAssist India — release review

> Historical preparation record. See [current release preparation](RELEASE-PREPARATION.md) and [deployed cloud account API](CLOUD-ACCOUNT-API.md) for subsequent work.
Prepared changes only. No PBX, Firebase, App Store, Play Console or public website deployment has been performed.

## Review the app

- Emergency screen, navigation and emergency-service claims removed.
- Privacy screen: authenticated JSON export, transcript deletion and retention, SMS-verified account deletion, subscription-management links, bundled privacy/terms and support email.
- Native calling: iOS PushKit/CallKit, Android FCM/native incoming notification; accept, reject, hang up, mute, cold-start recovery and call UUID matching. Incoming calls answer the pending SIP session instead of dialling the caller.
- Assistant: task-appropriate introduction, AI disclosure, availability check, intended-recipient check for personal content, conversational turn-taking, no invented account name, goodbye followed by real trunk hangup through AMI.
- Crash reporting in release builds, sanitised Dart error messages, no intentional transcript/request content in application logs.

See [number assignment](NUMBER-ASSIGNMENT.md) for the subsequent shared-outgoing versus paid-dedicated number change, inventory migration and PBX guards.

## Required configuration before device acceptance testing

1. Deploy the new worker and its `requirements.txt` in a Python virtual environment. Run one worker per schedule file. Retention and account API run in the same process so cancellation completes before cloud deletion.
2. Apply `firestore.rules`. Enable Firestore TTL for `accountDeletions.expiresAt` (only deletion markers, not task documents). Verify no other service writes transcript copies outside these collections.
3. Set Firebase Admin credentials and RevenueCat secret key on the worker. Enable secure HTTPS for the account API using the reviewed proxy example; do not expose port 9094 or `/internal/incoming` publicly. Build Flutter with `--dart-define=ACCOUNT_API_URL=https://YOUR_API_HOST`.
4. Set the Apple APNs signing key, key ID, team ID and bundle ID. Configure production/sandbox per build using `IOS_PUSH_ENV`. Enable Push Notifications and Voice over IP background modes on the registered app ID. A physical iPhone is required.
5. Add the matching Android `google-services.json` and Firebase SHA fingerprints. Configure the Google Services/Crashlytics Gradle plugins. Test FCM on a physical Android device with Google Play services. Verify full-screen intent eligibility/declaration and permission behavior in Play Console.
6. Review and include `incoming-calls.conf` ONLY for this app's DID routes. Pass the public E.164 DID, not the endpoint, to the new incoming context. Only paid assistant numbers accept incoming calls. The inbound trunk waits for the handset to register, then sends an INVITE carrying `X-CallAssist-ID`. Existing trunk routing for unrelated projects must remain untouched.
7. Configure iOS Crashlytics dSYM upload for release archives and verify a controlled non-production crash appears. Verify Android mapping upload after Firebase configuration.
8. Publish the prepared support/privacy/terms/deletion website after approval, replace draft labels/date with the effective policy date, and enter actual public URLs in store consoles and RevenueCat paywall settings. Support owner: rehaancubes@gmail.com.

## Acceptance gates

- Two physical devices on different networks: inbound/outbound, app foreground/background, screen locked, after OS termination/relaunch, Do Not Disturb, permission denied, Bluetooth, native phone-call interruption, Wi-Fi/mobile-data transition.
- Answer before INVITE: exactly one real call is answered. Decline before registration: trunk stops. Caller hangs up before answer: no indefinite ringing or stale connected screen.
- Assistant message, question, booking, update, busy recipient, refusal, wrong recipient, voicemail, hold and interruption scenarios. Confirm essential results. Inspect PBX channels/CDR after end_call: trunk released; no continued billable leg. Local tests cannot establish model quality or carrier teardown.
- Privacy on disposable test accounts: reauthentication required; cloud and local data deleted; scheduled jobs disappear from durable queue; other accounts unaffected; failed cleanup can be retried. Confirm RevenueCat deletion does not falsely claim subscription cancellation.
- Test afterCall, 24-hour and seven-day policies with aged fixture documents, and manual deletion. Verify backend logs and orphan audio cleanup.
- Sandbox purchase, restore, expiration, refunds, identity switching and billing management.
- Accessibility: VoiceOver, TalkBack, text enlargement, contrast, keyboard/focus, captions with hearing-disabled participants. Obtain permission for participant tests.

## Remaining earlier audit items outside this change

Secure WSS/valid certificates, TURN, production per-user SIP credential provisioning and pool capacity; Android signing; production purchase/entitlement configuration and server-side spending controls; sign-recognition quality and removal of any release demo fallback. These still block a store-ready claim.

## Operational limits to resolve before launch

The queue is single-worker and file-backed. A process failure during an outbound originate still needs reconciliation against Asterisk channels before replay. Incoming push delivery depends on OS power and notification policies; force-stop behavior is not guaranteed. iOS cancellation while suspended can remain visible until the bounded CallKit timeout if no SIP session is available. Do not claim instant cancellation in every device state.

Existing historical PBX logs, carrier CDR/recordings, provider data retention and backups require an operator inventory. New application transcript logging has been removed; this does not erase historical copies. The privacy policy remains a review draft until its statements and provider settings are verified.
