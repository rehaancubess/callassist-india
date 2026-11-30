#!/usr/bin/env python3
"""Provision SIP endpoints so more people can be signed in at once.

An endpoint is a private SIP login, one per account. It is not the same thing
as a public number: every accessibility caller presents the shared DID but
still needs an endpoint of their own, because two phones cannot share one
registration. So the number of endpoints, not the number of DIDs, is the cap
on how many users can be online.

Three things have to agree, or a line fails in a way that looks like a wrong
password:

  * PJSIP config on Asterisk, which owns the credential
  * sipCredentials/<extension> in Firestore, which is what the account API
    hands to the app
  * lineInventory/<extension>, which is what the allocator draws from

This writes all three from one generated password per endpoint, so they cannot
drift. Passwords are never printed, logged, or passed on a command line.

    ./tools/provision_lines.py                 # 8043513853-8043513859
    ./tools/provision_lines.py 8043513860 8043513861

Afterwards it prints the one sudo command needed to install the config, which
is deliberately left to you: it edits the PBX that carries live calls.

If Asterisk already defines the endpoints — as it did for 8043513853-59, which
existed in pjsip_endpoints.conf all along — do not generate anything. Adopt the
credentials it already has, so Asterisk stays the single source of truth:

    ssh -t astrisk@PBX_LAN_HOST 'sudo grep -A4 "^\[auth_80435138" \
        /etc/asterisk/pjsip_endpoints.conf' > /tmp/auths.txt
    ./tools/provision_lines.py --adopt /tmp/auths.txt && rm /tmp/auths.txt

Writing a generated password into Firestore for an endpoint Asterisk already
knows is worse than doing nothing: the allocator hands out a line, the app
registers with a password Asterisk never accepts, and it looks exactly like a
network fault.
"""
from __future__ import annotations

import json
import os
import re
import secrets
import subprocess
import sys
import urllib.error
import urllib.request

PROJECT = "callcentral-5526c"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT = [str(n) for n in range(8043513853, 8043513860)]
ENDPOINT = re.compile(r"^[0-9]{4,16}$")
MEDIA_ADDRESS = "PBX_HOST"

# Endpoints that exist on the PBX but must never be handed to an account.
# 8043513850 is the Airtel pilot and fallback caller ID; 8043513851 is where
# unprovisioned DIDs land. The allocator takes the lowest free entry, so
# leaving either in lineInventory gives the next person who signs up the
# number the carrier answers on.
RESERVED = {"8043513850", "8043513851"}

# Modelled on the working 8043513852 endpoint. Every line is deliberate: the
# app is a WebRTC softphone, so dropping webrtc/dtls/ice would leave it
# registering happily and then failing to pass audio.
TEMPLATE = """
[{ext}]
type=aor
max_contacts=2
qualify_frequency=30
qualify_timeout=10.0
remove_existing=yes

[auth_{ext}]
type=auth
auth_type=userpass
username={ext}
password={password}

[{ext}]
type=endpoint
context=from-internal
auth=auth_{ext}
aors={ext}
message_context=callcentral-message
transport=transport-ws
webrtc=yes
use_avpf=yes
media_encryption=dtls
ice_support=yes
media_use_received_transport=yes
media_address={media}
dtls_auto_generate_cert=yes
rtp_symmetric=yes
force_rport=yes
rewrite_contact=yes
dtmf_mode=rfc4733
direct_media=no
rtcp_mux=yes
bundle=yes
inband_progress=no
disallow=all
allow=ulaw,alaw
preferred_codec_only=yes
callerid={ext} <{ext}>
"""


def token() -> str:
    out = subprocess.run(["gcloud", "auth", "print-access-token"],
                         capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit("gcloud is not authenticated: " + out.stderr.strip()[:200])
    return out.stdout.strip()


def firestore(access: str, method: str, path: str, body=None, mask=()):
    url = ("https://firestore.googleapis.com/v1/projects/" + PROJECT +
           "/databases/(default)/documents/" + path)
    for field in mask:
        url += ("&" if "?" in url else "?") + "updateMask.fieldPaths=" + field
    request = urllib.request.Request(
        url, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + access,
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        return {"error": {"message": error.read().decode()[:200]}}


def occupied(access: str, ext: str) -> bool:
    """Whether this endpoint already belongs to somebody.

    Rewriting a live credential would sign that person out and leave the app
    retrying with a password Asterisk no longer accepts.
    """
    held = firestore(access, "GET", "lineInventory/" + ext)
    return "error" not in held and bool(
        held.get("fields", {}).get("uid", {}).get("stringValue"))


def adopt(path: str) -> None:
    """Copies the passwords Asterisk already has into Firestore.

    Input is the output of grepping the auth sections out of the PBX config.
    Nothing is printed but the extension names — the whole point is to move
    credentials without putting them on a screen or in a shell history.
    """
    section, found = "", {}
    with open(path) as handle:
        for line in handle:
            line = line.strip()
            match = re.match(r"^\[auth_([0-9]{4,16})\]$", line)
            if match:
                section = match.group(1)
                continue
            if section and line.startswith("password="):
                found[section] = line.split("=", 1)[1].strip()
                section = ""
    if not found:
        sys.exit("no auth sections found in " + path)

    skipped = sorted(RESERVED & set(found))
    for ext in skipped:
        found.pop(ext)
    for ext in skipped:
        print("reserved, not adopted: " + ext)
    if not found:
        sys.exit("nothing left to adopt")

    access = token()
    for ext, password in sorted(found.items()):
        wrote = firestore(access, "PATCH", "sipCredentials/" + ext,
                          {"fields": {"password": {"stringValue": password}}},
                          mask=("password",))
        if "error" in wrote:
            sys.exit("could not write sipCredentials/%s: %s"
                     % (ext, wrote["error"]["message"]))
        wrote = firestore(access, "PATCH", "lineInventory/" + ext,
                          {"fields": {"ready": {"booleanValue": True}}},
                          mask=("ready",))
        if "error" in wrote:
            sys.exit("could not write lineInventory/%s: %s"
                     % (ext, wrote["error"]["message"]))
    print("adopted %d endpoint(s) from Asterisk: %s"
          % (len(found), ", ".join(sorted(found))))
    print("delete the input file now: rm " + path)


def main() -> None:
    if sys.argv[1:2] == ["--adopt"]:
        if len(sys.argv) != 3:
            sys.exit("usage: provision_lines.py --adopt <auth-sections-file>")
        return adopt(sys.argv[2])

    wanted = sys.argv[1:] or DEFAULT
    for ext in wanted:
        if not ENDPOINT.fullmatch(ext):
            sys.exit("not an endpoint name: " + ext)
        if ext in RESERVED:
            sys.exit("%s is reserved by the dialplan and cannot be assigned" % ext)

    access = token()
    blocks, done, skipped = [], [], []
    for ext in wanted:
        if occupied(access, ext):
            skipped.append(ext)
            continue
        password = secrets.token_urlsafe(24)
        blocks.append(TEMPLATE.format(ext=ext, password=password,
                                      media=MEDIA_ADDRESS))
        # Credential first: an endpoint offered by the allocator before its
        # password exists hands the app a line it cannot register with.
        wrote = firestore(access, "PATCH", "sipCredentials/" + ext,
                          {"fields": {"password": {"stringValue": password}}},
                          mask=("password",))
        if "error" in wrote:
            sys.exit("could not write sipCredentials/%s: %s"
                     % (ext, wrote["error"]["message"]))
        wrote = firestore(access, "PATCH", "lineInventory/" + ext,
                          {"fields": {"ready": {"booleanValue": True}}},
                          mask=("ready",))
        if "error" in wrote:
            sys.exit("could not write lineInventory/%s: %s"
                     % (ext, wrote["error"]["message"]))
        done.append(ext)

    for ext in skipped:
        print("already assigned, left alone: " + ext)
    if not done:
        print("nothing to provision.")
        return

    path = "/tmp/pjsip_callassist_lines.conf"
    local = os.path.join(ROOT, "build", "pjsip_callassist_lines.conf")
    os.makedirs(os.path.dirname(local), exist_ok=True)
    header = ("; Generated by tools/provision_lines.py — do not hand-edit.\n"
              "; Passwords here must match sipCredentials/<extension> in\n"
              "; Firestore, which this script wrote in the same pass.\n")
    with open(local, "w") as handle:
        handle.write(header + "".join(blocks))
    os.chmod(local, 0o600)

    put = subprocess.run([os.path.join(ROOT, "tools", "pbx.sh"), "put",
                          local, path], capture_output=True, text=True)
    if put.returncode != 0:
        sys.exit("could not stage the config: " + put.stderr.strip()[:300])

    print("provisioned %d endpoint(s): %s" % (len(done), ", ".join(done)))
    print("credentials written to Firestore; config staged at " + path)
    print("\nInstall it (edits the live PBX, so it is left to you):\n")
    # No chown: Asterisk runs as root on this box, and naming a user that does
    # not exist breaks the && chain, which once skipped the duplicate-include
    # guard and appended a second #include. The guard is its own statement now.
    # The reload is "module reload res_pjsip.so" — this build has no
    # "pjsip reload", and asterisk -rx exits 0 even when the command is
    # unknown, so a wrong one fails silently and leaves the endpoints unloaded.
    print("""ssh -t astrisk@PBX_LAN_HOST 'sudo cp %s /etc/asterisk/pjsip_callassist_lines.conf; """
          """sudo chmod 640 /etc/asterisk/pjsip_callassist_lines.conf; """
          """grep -q pjsip_callassist_lines /etc/asterisk/pjsip.conf """
          """|| echo "#include pjsip_callassist_lines.conf" | sudo tee -a /etc/asterisk/pjsip.conf >/dev/null; """
          """sudo asterisk -rx "module reload res_pjsip.so"; sleep 2; """
          """sudo asterisk -rx "pjsip show endpoints" | grep -c "Endpoint:"'""" % path)
    print("\nThen delete the local copy: rm " + local)


if __name__ == "__main__":
    main()
