#!/usr/bin/env bash
#
# Run a command on the CallCentral Asterisk PBX, or copy a file to it.
#
# Connection details and the password come from tools/.pbx.env (gitignored),
# never from the command line — so no secret lands in shell history, in a
# permission prompt, or in a transcript.
#
#   ./tools/pbx.sh run  "asterisk -rx 'pjsip show endpoints'"
#   ./tools/pbx.sh sudo "asterisk -rx 'pjsip reload'"
#   ./tools/pbx.sh put  ./local.conf /tmp/remote.conf
#
# 'run' executes as the login user; 'sudo' runs the command through sudo.
#
# This is a stopgap. The right fix is SSH key auth on that box, after which
# this script and the stored password can both be deleted.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env_file="$here/.pbx.env"

if [[ ! -f "$env_file" ]]; then
  echo "error: $env_file is missing." >&2
  echo "Create it with:" >&2
  echo "  PBX_HOST=PBX_LAN_HOST" >&2
  echo "  PBX_USER=astrisk" >&2
  echo "  PBX_PASS=..." >&2
  exit 1
fi

# shellcheck disable=SC1090
source "$env_file"
: "${PBX_HOST:?PBX_HOST not set in .pbx.env}"
: "${PBX_USER:?PBX_USER not set in .pbx.env}"
: "${PBX_PASS:?PBX_PASS not set in .pbx.env}"
PBX_PORT="${PBX_PORT:-22}"

command -v expect >/dev/null || { echo "error: expect is not installed" >&2; exit 1; }

mode="${1:-}"
shift || true

ssh_opts=(
  -p "$PBX_PORT"
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR
  -o PubkeyAuthentication=no
)

# expect drives both the SSH password prompt and any sudo prompt. The password
# is passed via the environment, so it never appears in argv.
run_expect() {
  PBX_PASS="$PBX_PASS" expect "$here/pbx-auth.exp" "$@"
}

case "$mode" in
  run)
    [[ $# -ge 1 ]] || { echo "usage: $0 run <command>" >&2; exit 1; }
    run_expect ssh "${ssh_opts[@]}" "$PBX_USER@$PBX_HOST" "$*"
    ;;
  sudo)
    [[ $# -ge 1 ]] || { echo "usage: $0 sudo <command>" >&2; exit 1; }
    # The whole command runs under one root shell. Without the wrapper, a
    # `sudo a && b` only elevates `a` — `b` runs as the login user and, for
    # anything touching systemd, stalls on a polkit prompt.
    remote=$(printf '%q' "$*")
    # -t gives sudo a TTY so it can prompt; expect answers it.
    run_expect ssh -t "${ssh_opts[@]}" "$PBX_USER@$PBX_HOST" "sudo bash -c $remote"
    ;;
  get)
    [[ $# -eq 2 ]] || { echo "usage: $0 get <remote> <local>" >&2; exit 1; }
    umask 077
    run_expect scp -P "$PBX_PORT" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o LogLevel=ERROR \
      -o PubkeyAuthentication=no \
      "$PBX_USER@$PBX_HOST:$1" "$2"
    ;;
  put)
    [[ $# -eq 2 ]] || { echo "usage: $0 put <local> <remote>" >&2; exit 1; }
    run_expect scp -P "$PBX_PORT" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o LogLevel=ERROR \
      -o PubkeyAuthentication=no \
      "$1" "$PBX_USER@$PBX_HOST:$2"
    ;;
  *)
    echo "usage: $0 {run|sudo|put} ..." >&2
    exit 1
    ;;
esac
