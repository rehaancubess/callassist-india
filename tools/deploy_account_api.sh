#!/usr/bin/env bash
# Only the allowlisted account-service sources are uploaded. Never build from
# the workspace root, which contains private local provisioning files.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
stage="$(mktemp -d /tmp/callassist-account-deploy.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/audio_worker"
cp "$root/backend/account_server.py" "$root/backend/requirements-account.txt" "$stage/"
cp "$root/backend/Dockerfile.account" "$stage/Dockerfile"
for name in __init__ privacy lines account_bridge; do
  cp "$root/backend/audio_worker/$name.py" "$stage/audio_worker/"
done
# Sandbox line allocation is opt-in, per deploy:
#
#     ALLOW_SANDBOX_NUMBERS=true ./tools/deploy_account_api.sh
#
# It lets a RevenueCat Test Store purchase claim a real DID, which is the only
# way to exercise the assistant before Apple or Google can actually sell. Since
# --set-env-vars replaces the whole set, a plain deploy removes the flag again
# rather than leaving it set on the service — the safe direction to fail.
sandbox_env=""
if [ "${ALLOW_SANDBOX_NUMBERS:-}" = "true" ]; then
  sandbox_env=",ALLOW_SANDBOX_NUMBERS=true"
  echo "WARNING: deploying with sandbox numbers ENABLED — Test Store purchases" >&2
  echo "         will be granted real DIDs on the live trunk." >&2
fi

gcloud run deploy callassist-account-api \
  --project=callcentral-5526c --region=asia-south1 --source="$stage" \
  --service-account=callassist-account-api@callcentral-5526c.iam.gserviceaccount.com \
  --build-service-account=projects/callcentral-5526c/serviceAccounts/callassist-build@callcentral-5526c.iam.gserviceaccount.com \
  --set-secrets=REVENUECAT_SECRET_API_KEY=callassist-revenuecat-secret:latest \
  --set-env-vars=GOOGLE_CLOUD_PROJECT=callcentral-5526c,ACCESS_CALLER_ID=+918043513852,SIP_HOST=PBX_HOST,SIP_WEBSOCKET_URL=wss://sip.callassistindia.com/ws"$sandbox_env" \
  --memory=256Mi --cpu=1 --min=0 --max=2 --concurrency=20 --timeout=90 \
  --allow-unauthenticated --quiet
