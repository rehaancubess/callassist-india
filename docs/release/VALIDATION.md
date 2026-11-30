# Review validation — 6 September 2026

> Historical preparation record. See [current release preparation](RELEASE-PREPARATION.md) and [deployed cloud account API](CLOUD-ACCOUNT-API.md) for subsequent work.
Prepared locally; no backend, PBX configuration, Firestore rules or public pages were deployed.

## Passed

- Flutter static analysis: no issues.
- Flutter regression suite: 229 tests.
- Python backend suite: 200 tests, including mocked privacy authorization, deletion ordering, schedule cancellation and assistant end-call behavior.
- Android debug APK build.
- iOS unsigned debug app build.
- Review website production build and lint of authored `app` pages (`npx oxlint app`). Dependency installation reported zero known vulnerabilities.
- Review website routes returned HTTP 200 locally. Screenshots in this folder are Flutter widget review captures, not production device screenshots.

The scaffold-wide website lint still reports issues in unused generated UI catalog components/hooks. Those files were not modified; the authored pages pass their scoped lint.

## Not established by these checks

Live carrier teardown and billing cessation, physical-device background/terminated calling, production push delivery, real Firebase/RevenueCat deletion, assistant conversational quality, store purchases and production signing require the acceptance checks in [REVIEW.md](REVIEW.md). Successful builds and mocked tests do not establish store readiness.

For assistant hangup, the worker captures the exact carrier-facing channel from AMI OriginateResponse and issues AMI Hangup after the assistant's goodbye audio drains. Verify both channel release and carrier CDR duration on a live test call before launch.

## Subsequent number-assignment change

After separating shared outgoing accessibility calls from paid dedicated assistant numbers, Flutter analysis passed with no issues, the full Flutter suite passed **228 tests**, and the full backend suite passed **218 tests**. The app count replaces seven old fixed-pool tests with five server-allocation tests and adds one incoming-rejection test. Added backend cases cover payment policy, exclusive/idempotent allocation, unchanged private endpoints on upgrade, ownership, inventory exhaustion, expiry, incoming blocking and authenticated API identity.

No native platform source changed for this follow-up; the earlier native debug builds predate it. Firestore transaction contention, live RevenueCat responses and actual trunk Caller-ID/routing remain unverified. See [NUMBER-ASSIGNMENT.md](NUMBER-ASSIGNMENT.md) for migration and acceptance requirements.
