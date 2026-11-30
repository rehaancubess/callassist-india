# Android setup

## Moved to Mobil80 — 18 September 2026

Android CallAssist India now lives on the **Mobil80** Play developer account (Organisation, `8358366100776144283`), app `4972162344145050266`, package **`com.mobil80.callassist`**. iOS stays on XcelAudit (`com.xcelaudit.callassist`).

- The XcelAudit listing (`com.callcentral.callcentral`, app `4973472251026914130`) was never published. It is left untouched. Play never reuses a package name, which is why Mobil80 has a new one.
- `android/app/build.gradle.kts`: `applicationId = "com.mobil80.callassist"`; the Kotlin namespace is unchanged.
- Firebase: Android app `1:920252568344:android:64b62afb387a5a0bcf446d` ("CallAssist India (Mobil80)"), with `android/app/google-services.json` regenerated. Six SHA fingerprints are registered: debug, upload, and Play app signing (SHA-1 `b48bad76…`, SHA-256 `b4ce009a…`). The Play Integrity API is enabled on the project.
- Play app signing is managed by Google. The upload key is the same `android/upload-keystore.jks` as before.
- Release `1.0.0 (3) - first Mobil80 build` was published to internal testing on 18 September 2026. The track has no testers yet; the user is adding them.
- Subscription `assistant` ("Assistant", Digital app sales · Service), both base plans Active in 174 countries/regions:
  - `monthly`: USD 6.99, India INR 650, 7-day grace.
  - `yearly`: USD 69.99, India INR 6,500, 14-day grace (Play's default for yearly).
- RevenueCat: the existing "CallAssist (Play Store)" app `appfa97acfe9d` now has package `com.mobil80.callassist`. Its SDK key, products and offering mapping are unchanged, so no app code changed for purchases. The existing service account `callassist-revenuecat@callcentral-5526c.iam.gserviceaccount.com` was invited to Mobil80 (CallAssist India only: view app info, view financial data, manage orders and subscriptions). Status: Active.
- Real-time developer notifications on the Mobil80 app use `projects/callcentral-5526c/topics/Play-Store-Notifications`, "Subscriptions and voided purchases only". A test notification was sent.
- Still needed before production: store listing and graphics (Play phone screenshots must be at most 2:1, so the 1290×2796 iPhone captures cannot be reused), the App content declarations, a published privacy policy URL, and reviewer sign-in details, which the user enters.

The notes below describe the original XcelAudit setup from 7 September.

## Original XcelAudit setup — 7 September 2026

## Configured

- Play developer: XcelAudit Technologies LLP (`5804486362298642450`).
- Existing CallAssist India app: `4973472251026914130`, package `com.callcentral.callcentral`. Android application ID and RevenueCat match this existing listing. Kotlin namespace and iOS bundle ID remain `com.xcelaudit.callassist`.
- Firebase project: `callcentral-5526c`; active Android app: `1:920252568344:android:7f9fc659fc249328cf446d`. Native configuration is in `android/app/google-services.json`.
- Debug, upload, and downloaded Play signing certificate SHA-1/SHA-256 fingerprints registered (10 entries). The initial `com.xcelaudit.callassist` Firebase Android registration is unused and retained, not deleted.
- Private upload signing created with user approval: `android/upload-keystore.jks`, alias `upload`, RSA 2048; passwords in `android/key.properties`. Both are mode 0600 and gitignored. Back these files up securely before changing machines. No off-machine backup has been made.
- Release builds require upload signing and never fall back to debug signing.
- Signed release AAB built successfully: `build/app/outputs/bundle/release/app-release.aab`, version 1 (1.0.0), 75.8 MB.
- Published `1.0.0 - Android setup review` to internal testing with explicit user approval on 7 September 2026 at 12:00. Play confirms Available to internal testers. No testers are assigned and no production release was performed.
- RevenueCat project `20051e88`, Google Play app `appfa97acfe9d`; Android public SDK key configured in `lib/config/purchase_config.dart`.
- Dedicated service identity created with user approval: `callassist-revenuecat@callcentral-5526c.iam.gserviceaccount.com` (ID `110548559293543270640`). Cloud roles: Pub/Sub Editor, Monitoring Viewer. JSON key created and protected in `tools/.credentials/revenuecat-google-play.json`; original download is mode 0600 at `~/Downloads/callcentral-5526c-adfad18809c6.json`. These are private credentials; never publish or commit them.
- Play access confirmed Active for the service account with CallAssist-only app information, app quality, financial data, and orders/subscriptions permissions. No other Play apps, release permissions, admin, or store-presence permissions selected. Active status was verified in the Play user list.

## Compatibility fix

The first release build failed because CallKit 3.1.5 compiled against Coil 1 while RevenueCat UI selected Coil 2 at runtime. Vendored `third_party/flutter_callkit_incoming` preserves the upstream MIT license, Dart and iOS source. Android uses Coil 2.4.0 and delegates avatar cropping to Coil's CircleCropTransformation. See `CALLASSIST-PATCH.md` in that directory. Cleaning stale plugin outputs and rebuilding passed release minification; no missing-class warnings were suppressed.

## Validation

Signed AAB release build passed including R8 minification. Four purchase/accessibility incoming-call tests passed. No Android device or real purchase was tested.

## Remaining blockers and work

1. RevenueCat JSON upload and save completed. After publishing the internal release and running Check credentials, RevenueCat confirms Valid credentials. The earlier package-not-found error is resolved. Do not create another key.
2. Real-time developer notifications are **connected and verified** (16 September 2026). Play publishes to `projects/callcentral-5526c/topics/Play-Store-Notifications` with content "Subscriptions and voided purchases only"; RevenueCat subscribes as `RevenueCat-Subscriber-appfa97acfe9d` and recorded a Play test notification at 03:28 UTC. RevenueCat's own "Connect to Google" only creates its subscription — the Play Console checkbox and topic must be set separately, and the topic needed `roles/pubsub.publisher` for `google-play-developer-notifications@system.gserviceaccount.com`, which it did not have.
3. Google Play reports “There is an issue with your payments profile” and asks the account owner to resolve it. Do not claim purchases work until this is fixed.
4. Play subscription `assistant` exists with base plans `monthly` and `yearly`, both Active across 174 countries/regions, and both are mapped in RevenueCat: the `default` offering's `assistant_monthly`/`assistant_yearly` packages carry `assistant:monthly`/`assistant:yearly` beside the App Store products, and the `assistant` entitlement holds all six. Assistant Plus stays retired; its entitlement is kept only so existing subscribers keep their plan. **Play prices do not match iOS**: monthly is USD 6.99 (INR 650) against Apple's $7.49, and yearly is INR 6,500 against $74.90. Decide whether to re-price before any public release.
5. Internal testers are assigned (16 September 2026): the existing **Mobil80** email list — `ashwin@`, `fazil@`, `mallikarjun@`, `rehaan@mobil80.com` — is ticked on the internal track, which moved it from Inactive to Active, and the same list is already the licence-tester list, so those accounts buy without being charged. `rehaancubes@gmail.com` is in neither list; the user said they would add it themselves. A purchase/restore/expiry test and a Firebase phone sign-in/FCM test on a real device are still outstanding. Dedicated numbers require qualifying payment; trials/sandbox are rejected on the production PBX.
6. Version `1.0.0+2` was built and published to internal testing on 16 September 2026 at 09:20 as "1.0.0 (2) - account API, assistant hand-off": 74.2 MB bundle, 7.98 MB update, target SDK 36, no devices lost, 49 newly supported phones, not reviewed. Play rejects a repeated version code, so bump `version:` in `pubspec.yaml` before every upload. The browser upload tool caps at 10 MB, so the bundle has to be dragged in by hand — or the Play Developer API used, which would need release permissions this project's service account deliberately lacks.
6. Cloud Run account API and owner-only SIP credential delivery are now deployed (see CLOUD-ACCOUNT-API.md). The previously uploaded Android build predates this integration and must be rebuilt before it can use it. Trusted WSS and further endpoint inventory remain production calling work.

## Console links

- [Internal release draft](https://play.google.com/console/u/0/developers/5804486362298642450/app/4973472251026914130/tracks/4701248886247458062/releases/1/prepare)
- [RevenueCat Android app](https://app.revenuecat.com/projects/20051e88/apps/appfa97acfe9d)
- [Service account keys](https://console.cloud.google.com/iam-admin/serviceaccounts/details/110548559293543270640/keys?project=callcentral-5526c)

References: [Firebase phone authentication](https://firebase.google.com/docs/auth/android/phone-auth), [RevenueCat Google Play credentials](https://www.revenuecat.com/docs/service-credentials/creating-play-service-credentials).
