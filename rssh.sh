#!/bin/bash
# Helper: run a command on a VPN server over SSH (with retries).
# Usage: ./rssh.sh 'command'  |  ./rssh.sh -f localfile 'cat > /root/file'
# Host override: MYVPN_HOST=1.2.3.4 [MYVPN_USER=root MYVPN_PASS=...] ./rssh.sh ...
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
DEFAULT_HOST=$(python3 -c "import json;print(json.load(open('$DIR/secrets/server.json'))['host'])")
HOST="${MYVPN_HOST:-$DEFAULT_HOST}"

CFG="$DIR/secrets/server.json"
if [ -n "${MYVPN_HOST:-}" ] && [ -f "$DIR/secrets/server-$MYVPN_HOST.json" ]; then
  CFG="$DIR/secrets/server-$MYVPN_HOST.json"
fi
if [ -n "${MYVPN_HOST:-}" ] && [ "$MYVPN_HOST" != "$DEFAULT_HOST" ] \
   && [ "$CFG" = "$DIR/secrets/server.json" ] && [ -z "${MYVPN_PASS:-}" ]; then
  echo "[rssh] для $MYVPN_HOST нет secrets/server-$MYVPN_HOST.json и не задан MYVPN_PASS" >&2
  exit 1
fi

USER="${MYVPN_USER:-$(python3 -c "import json;print(json.load(open('$CFG'))['user'])")}"
if [ -n "${MYVPN_PASS:-}" ]; then
  export SSHPASS="$MYVPN_PASS"
else
  export SSHPASS=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
fi
STDIN_FILE=""
if [ "${1:-}" = "-f" ]; then STDIN_FILE="$2"; shift 2; fi
CMD="${1:?command required}"
for i in 1 2 3 4 5; do
  if [ -n "$STDIN_FILE" ]; then
    sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      -o ConnectTimeout=15 -o ServerAliveInterval=15 -o NumberOfPasswordPrompts=2 \
      "$USER@$HOST" "$CMD" < "$STDIN_FILE" && exit 0
  else
    sshpass -e ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
      -o ConnectTimeout=15 -o ServerAliveInterval=15 -o NumberOfPasswordPrompts=2 \
      "$USER@$HOST" "$CMD" && exit 0
  fi
  echo "[rssh] attempt $i failed, retrying..." >&2
  sleep 3
done
echo "[rssh] all attempts failed" >&2
exit 1
