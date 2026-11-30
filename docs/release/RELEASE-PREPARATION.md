# CallAssist India — release preparation, 9 September 2026

Scope: accessibility calling and the assistant remain in the first release. Payments are deferred for now. This is a preparation record, not a store submission or a claim that device acceptance passed.

## Prepared in this pass

- Removed the live-call sign-input screen and scripted demo, camera package, and camera usage description. Android explicitly removes inherited camera permission.
- Typed replies show progress, prevent duplicate sends, keep failed drafts for retry, and distinguish server acceptance from confirmed audible delivery.
- Text contrast is checked for core text/brand/calling/assistant color pairs in both themes. Contact import confirms the count and account syncing before copying.
- Phone text enlargement is preserved alongside the in-app reading-size preference. Call-screen empty states scroll; call controls have screen-reader names and disabled states.
- Bundled privacy text and website privacy text match. Camera/Roboflow processing is no longer described as an available release feature.
- Legal documents have an error state and retry instead of an indefinite loading spinner.

## Store content to prepare

Use STORE-LISTING.md for the draft description and DATA-DISCLOSURES.md for the data inventory. Do not advertise sign recognition, unlimited free minutes, or unverified language coverage. The emergency-calling disclaimer was dropped from the listings on 2026-09-20; see STORE-LISTING.md. Both account types remain available; accessibility accounts are outgoing-only, and paid assistant accounts require dedicated-number provisioning.

Public routes prepared locally: /privacy, /terms, /support, /delete-account. Publish them on the chosen domain before entering URLs in either store. The policy date remains explicitly a review date until production data handling has been verified.

Review screenshots are widget captures using fictional data. They are useful for review, but must not be represented as final signed-device captures. Capture release-device home, assistant request confirmation, active captions/typed replies, result, and privacy controls after the PBX is repaired.

## Privacy acceptance, using disposable accounts

1. Create two isolated accounts. Export each and verify the export contains only that account's data.
2. Change transcript retention and verify the setting survives relaunch. Use aged fixtures to verify server cleanup; check requests/results separately from full transcripts.
3. Schedule a test request, then delete the account after reauthentication. Confirm the durable queue entry, Firebase Auth record, Firestore account data, tokens, and RevenueCat customer are removed. Confirm the other account is unaffected.
4. With the PBX unavailable, verify deletion reports incomplete cleanup and can be retried. Never treat deleting only Firebase Auth as complete deletion.
5. Verify cancellation links explain that deleting an account does not cancel store subscriptions.
6. Inventory temporary speech files, historical logs and backups; confirm actual provider retention before finalizing disclosures. No production data was deleted by this preparation task.

## Physical-device acceptance still required

VoiceOver/TalkBack navigation; largest supported system text sizes; keyboard visible during a call; dark mode and contrast; permission refusal and recovery; screen locking; interrupted connectivity; Bluetooth; spoken replies and captions with consenting recipients. Include deaf and hard-of-hearing participants in usability testing. Automated widget tests are not a substitute for these checks.

## External blockers, unchanged

PBX carrier link repair and real-call audio/hangup testing; trusted WSS and TURN; verified endpoint/DID capacity; payments and purchase lifecycle; production push; monitoring/alerts; public domain and pages; final store-console declarations and reviewer access. Cloud account API deployment is already complete—older review documents describe its earlier preparation state.

## Verified policy references

Apple requires an in-app account-deletion initiation path for apps supporting account creation: https://developer.apple.com/support/offering-account-deletion-in-your-app/

Google Play requires the relevant in-app deletion pathway and an accessible external deletion-request link: https://support.google.com/googleplay/android-developer/answer/13327111

Declare actual app and third-party processing rather than inferring disclosures from permissions alone: https://developer.apple.com/app-store/app-privacy-details/ and https://support.google.com/googleplay/android-developer/answer/10144311

## Automated validation for this pass

Flutter static analysis: clean. Full app suite: 281 passing tests, including main-screen layouts at 100%, 160%, and 200%, reply progress/failure behavior, migration of legacy sign preferences, privacy settings, and core text contrast. Website production build and authored-page lint passed. Four review screenshots refreshed (home, privacy, assistant request, call composer). Device/carrier acceptance remains pending; these screenshots do not demonstrate an actual connected call.

Android debug build passed; the merged Android manifest has no camera permission. iOS unsigned debug build passed after removing the camera package. Neither build was installed on a physical device during this task.
