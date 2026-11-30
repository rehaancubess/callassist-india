# Cloud account API migration

Deployed 7 September 2026 after user approval of the backend IAM scopes. Stable API: https://callassist-account-api-920252568344.asia-south1.run.app. Current revision: callassist-account-api-00002-mr4. Public health check: /v1/health (Google intercepts /healthz).

## Architecture

- `backend/account_server.py` runs in Cloud Run in `asia-south1`, alongside the existing Firebase database. It verifies revoked Firebase ID tokens and derives all ownership from the verified UID.
- Line allocation/payment verification and cloud profile operations execute in Cloud Run. RevenueCat credentials are supplied by Secret Manager; no service-account key is bundled in the container.
- Exporting local scheduled calls, cancelling them before account deletion, and incoming call actions use the private `pbxCommands` Firestore mailbox. Client rules deny access. Only backend IAM identities can use it. Commands expire and are transactionally claimed once; request tokens and SIP passwords are not stored there.
- Account deletion writes the existing deletion tombstone, waits for the PBX to confirm there are no active calls and to cancel scheduled calls, then deletes cloud records. If the PBX is unavailable, deletion returns an error and must be retried. The tombstone prevents new calls during this state.
- The line response delivers the assigned endpoint's password from the admin-only `sipCredentials` collection over HTTPS. The handset keeps it in memory and clears it on sign-out. Store builds no longer require an embedded shared SIP password.

## Deployment

`tools/deploy_account_api.sh` stages an explicit file allowlist and deploys `callassist-account-api` in project `callcentral-5526c`. It requires:

- Runtime identity `callassist-account-api@callcentral-5526c.iam.gserviceaccount.com`: Firestore read/write, Firebase Authentication user management, and access to the named RevenueCat secret.
- Build identity `callassist-build@callcentral-5526c.iam.gserviceaccount.com`: Cloud Run Builder.
- Secret `callassist-revenuecat-secret` containing the existing authorized RevenueCat secret.
- Deployment of the restrictive client Firestore rules and TTL on `pbxCommands.expiresAt`.
- The new PBX command worker, enabled with `CLOUD_ACCOUNT_MAILBOX=true`.
- Credential provisioning only for verified, owned endpoint inventory, and enforcement of the existing server-owned outbound caller-ID guard.

The public Cloud Run URL serves authenticated app requests; the application verifies Firebase tokens itself. Unknown and `/internal/*` routes return 404. Instances scale from zero to two, with a 90-second request timeout. Billing was verified enabled. Cloud Run/build/artifact/secret APIs were enabled and the runtime identity created. All listed IAM grants and the Cloud Run deployment completed. Firestore rules are deployed and mailbox TTL is enabled. The PBX mailbox is active with CLOUD_ACCOUNT_MAILBOX=true. One existing ready endpoint has private credential storage. The migrated 8043513852 endpoint has server-owned outgoing caller-ID enforcement; its shared public number rejects incoming calls. Other endpoint migrations still require operator verification.

## Validation and remaining work

27 backend tests pass (account API, mailbox behavior, payment and line policy); 15 Flutter line/call/configuration tests pass. Static analysis and diff whitespace checks pass.

Live verification passed: stable HTTPS health, unauthenticated line request 401, internal route 404, authenticated owner line assignment with private credentials, and export through the cloud-to-PBX mailbox. The stable URL is now the default in AccountService. The signed iPhone release built successfully at build/ios/iphoneos/Runner.app (103 MB). Installation is pending reconnecting/unlocking the iPhone; a physical end-to-end call is not yet verified. Temporary secret-transfer copies were removed after successful Secret Manager storage and testing. PBX backups are in /home/astrisk/callassist-backups/cloud-account; the service drop-in is cloud-account.conf.

Airtel registration and Ethernet carrier were confirmed restored during this work. SIP still uses the existing public WebSocket route. A trusted WSS endpoint and media connectivity checks remain part of the production calling work when the domain is available; the account API's stable HTTPS URL does not itself supply WSS or TURN.
