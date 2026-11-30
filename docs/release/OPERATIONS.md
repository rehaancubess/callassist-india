# Operations and recovery — review before enabling

## Monitoring

Install the worker dependencies in `.venv` and use that interpreter in the service. `/healthz` returns 503 if Firebase or AMI is unavailable. The supplied systemd timer checks it every minute. Set an HTTPS `ALERT_WEBHOOK_URL` for an operator-owned destination before enabling the supplied failure hook. No alert has been sent or scheduled by this change.

Add an external HTTPS uptime check for the API, plus alerts for worker restarts, missed retention sweeps, push errors, trunk balance/spend, disk space and Firebase billing. A local health check alone cannot detect public network outages or missing provider credentials. Alert thresholds and recipient remain deployment decisions.

Enable Crashlytics only in release builds (implemented). Add the Firebase-supported Xcode dSYM upload phase to archives and verify symbolication. Upload Android mapping files through the configured Crashlytics Gradle plugin. Do not include phone numbers, request bodies or transcripts in diagnostic custom keys. The worker now avoids logging transcript text; inspect and dispose of historical logs separately under the approved retention policy.

## Backups

Use encrypted, access-controlled backups for PBX configuration and deployment artifacts. Exclude service-account keys, APNs keys and environment secrets from general backups; use the operator's secret manager. Do not automatically back up temporary speech audio or transcript collections.

For account/queue backups, choose and publish a retention period before enabling them. Keep a deletion ledger long enough to cover every restorable backup and apply it before any restored system accepts traffic. The current seven-day deletion-marker TTL requires backups to expire within seven days, or an explicitly extended deletion ledger. Never restore old jobs directly into a live outbound queue: it can repeat calls the user cancelled.

## Recovery sequence

1. Stop new outbound requests and scheduling. Preserve current channel/CDR identifiers for reconciliation, without copying private call content into incident notes.
2. Inspect the worker, AMI, ARI, trunk and Firebase health. Restore configuration or roll back the reviewed release; keep existing provider credentials in the secret manager.
3. Reconcile persisted scheduled jobs against live channels, completed results and account-deletion records. Drop deleted/cancelled jobs and expired jobs. Do not blindly replay an originate whose outcome is unknown.
4. Apply overdue transcript cleanup and deletion markers to any restored account data before enabling writes.
5. Verify with consenting test destinations: voice in both directions, captions, one assistant message, explicit trunk hangup, incoming push and cancellation. Inspect CDR for the ended call.
6. Reopen traffic gradually and monitor failures, latency and costs.

## Caller ID and typed speech

Only assistant users get their own number. Every accessible user calls out from
the shared number +91 80435 13852. Each account also has a private SIP login
(8043513852-8043513859), which is never shown to anyone.

On the PBX, `[outbound-cli]` in `/etc/asterisk/extensions.conf` runs
`Gosub(callassist-authorize-outgoing)` for `^804351385[2-9]$`. That asks the
worker's `/internal/outgoing` which number to present. Before 2026-09-17 it ran
for 8043513852 only, so an accessible user on another login showed that login
as their number. If outgoing calls from these lines fail with cause 21, this
check is refusing them: the worker is down, or the line is not assigned.

Typed speech needs the worker's far-end observer: `OBSERVE_FAR_END=1` with
`OBSERVE_FAR_END_UNTIL=4102444800`, in both the unit file and the
`audio-diagnostics.conf` drop-in. Without it, the sentence plays on the PBX but
the other person hears nothing. At the start of every call, worker.log should
say "observing what the far end of … hears".

## Website (callassistindia.com)

Firebase Hosting serves the landing page and legal pages from
`review-site/dist/client`, which is build output and not in git. Rebuild before
deploying:

    cd review-site && npm run build && cd .. && firebase deploy --only hosting --project callcentral-5526c

`callassistindia.com` points at Firebase (DNS on Cloudflare, `A 199.36.158.100`
and the `hosting-site=` TXT record, DNS only). `www` redirects to the bare
domain through a Cloudflare redirect rule. The paths `/privacy`, `/terms`,
`/support`, `/delete-account` and `/delete-data` are the ones the store
listings link to. `tools/build_legal_site.py` and `hosting/public` are the
older plain pages and are no longer deployed.

## Secure signalling (wss)

Since 2026-09-18 phones connect to `wss://sip.callassistindia.com/ws`. Cloud
Run hands that URL out as `SIP_WEBSOCKET_URL`, and the app accepts whatever it
is given, so switching or rolling back needs no app build. The domain's DNS is
on Cloudflare. A Cloudflare Tunnel (`callassist-sip`, systemd service
`cloudflared` on the PBX, config in `/etc/cloudflared/`) carries only `/ws` to
Asterisk's transport-ws on `localhost:8088` and answers 404 for everything
else, because that port also serves ARI. Cloudflare issues and renews the
certificate.

Asterisk pings each registered phone every 30 s (`qualify_frequency`), which
keeps the WebSocket from going idle. A connection that never registers is
closed after about 32 s, as it was on the old `ws://` path.

If phones stop registering, check `systemctl status cloudflared` and
`cloudflared tunnel info callassist-sip` on the PBX. To roll back, run
`gcloud run services update callassist-account-api --region asia-south1
--update-env-vars SIP_WEBSOCKET_URL=ws://PBX_HOST:8090/ws`. Once every
tester is on wss, remove the router forward for public port 8090.

## Assistant number stock

Every DID in 8043513853-8043513859 rings whether or not anyone has bought it, so
the pool is stocked ahead of demand: a `dedicatedNumbers/+91…` document with
`{"ready": true}` and no `uid` is inventory an account can claim the moment its
subscription verifies. Marking one ready does not put it in anyone's hands —
`Lines.assign` still requires a paid, unrefunded, non-sandbox entitlement — so
the only effect of stocking early is that a paying user is not told to wait.

An unsold number answers rather than failing. `[callassist-answer]` asks
`/internal/answer` first and, when that declines, asks `/internal/unassigned` to
find out *which* decline it was:

| state | `dedicatedNumbers` document | caller hears |
|---|---|---|
| unsold stock | absent, or `ready` with no `uid` | the recorded invitation |
| someone's number, plan lapsed | has a `uid` | nothing; hangup 21 |
| number of a deleted account | `quarantined: true` | nothing; hangup 21 |
| worker or Firestore down | unreadable | nothing; hangup 21 |

Only the first is advertised. A lapsed subscriber's callers and every caller
during an outage must not hear a pitch, which is why `Lines.unassigned` raises
on an unreadable inventory instead of returning `False`, and why the dialplan
treats anything other than the exact string `free` as "hang up".

To change the wording, edit `backend/deploy/greeting.txt` and re-record it in the
assistant's own voice on the PBX, where the OpenAI key already is:

    ./tools/pbx.sh put tools/make_greeting.py /tmp/make_greeting.py
    ./tools/pbx.sh put backend/deploy/greeting.txt /tmp/greeting.txt
    ./tools/pbx.sh run "$REL/.venv/bin/python3 /tmp/make_greeting.py --root $REL \
        --env /home/astrisk/callcentral/.env --text /tmp/greeting.txt"
    # then, as root:
    install -m 644 /tmp/callassist-available.wav \
        /var/lib/asterisk/sounds/en/callassist-available.wav

The output is 8 kHz mono, which Asterisk plays without transcoding. Asterisk
picks the file up on the next call; no reload is needed. If the file is missing,
`Playback` fails and the dialplan falls through to the hangup, so a bad recording
degrades to the old silence rather than to an answered-but-silent call.

The shared accessibility DID (…3852) is deliberately not in this range and has no
inbound route at all. A recipient who calls it back still reaches nothing.

## Support deletion requests

The public page provides a real email request pathway. The operator must verify account ownership without asking for emailed SMS codes or passwords, then use the same deletion workflow with the authenticated owner. If the owner cannot sign in, use a documented identity-verification process before any privileged deletion. Confirm scheduled jobs and active calls are settled, clear support correspondence if requested, and provide an honest completion status. Do not manually delete only the Firebase Auth user and leave cloud/queue data behind.
