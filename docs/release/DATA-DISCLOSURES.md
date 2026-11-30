# Data disclosure worksheet — verify against release configuration

Updated 9 September 2026: camera/sign input removed from the release UI and camera permission removed.

Updated 20 September 2026: `NSCameraUsageDescription` is back in `ios/Runner/Info.plist`, and this does **not** mean the camera is used. Apple rejected the first upload with ITMS-90683 because `flutter_webrtc` links the capture APIs whether or not the app calls them, and the static check only looks at symbol references. `PERMISSION_CAMERA` is still off in the Podfile, the app never requests camera access, and the App Privacy declaration correctly lists no camera or photo data. The purpose string says so in plain words. Nothing here changes what is collected.

This is a worksheet, not a submitted App Privacy or Data Safety declaration.

| Data | Purpose | Recipients / storage | Linked to account |
|---|---|---|---|
| Name, phone number, user identifier | Authentication, call introduction | Firebase, backend; caller name to recipient | Yes |
| Imported contact names/numbers | Contact selection and request planning | Device, Firestore, OpenAI when planning needs them | Yes |
| Audio, typed text, captions | Calling, transcription, speech, translation | PBX, telephone provider, OpenAI | Call-associated |
| Requests, transcripts, results | Assistant execution and history | Backend, device, Firestore, OpenAI | Yes |
| Purchase records / entitlements | Paid access | Apple/Google, RevenueCat | Yes |
| Push token | Incoming call alerts | Firebase/Apple, Firestore | Yes |
| Crash data / device diagnostics | Reliability | Firebase Crashlytics | SDK installation identifier; no explicit account ID added |
| Support correspondence | Responding to support/deletion requests | Gmail support mailbox | As provided |

No advertising/tracking SDK has been intentionally added. Assess each provider's actual SDK collection and store-specific meaning of “collected”, “shared”, “tracking”, “ephemeral processing” and “linked” before answering. Do not assume that service-provider processing is exempt without checking the applicable form's definition.

Current SIP transport is still cleartext signalling; do not answer that all user data is encrypted in transit until WSS and all production endpoints are configured and tested. Temporary audio clips and historical logs require verification. Account deletion must be tested end to end before declaring it supported in a production release.

Sources for review:
- https://developer.apple.com/app-store/app-privacy-details/
- https://support.google.com/googleplay/android-developer/answer/10787469
- https://support.google.com/googleplay/android-developer/answer/13327111
