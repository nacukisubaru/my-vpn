#!/bin/bash
# Обёртка над API панели 3x-ui (панель слушает только localhost на сервере).
#   ./xui-api.sh GET  /panel/api/inbounds/list
#   ./xui-api.sh POST /panel/api/inbounds/update/1 payload.json
# Хост можно переопределить:
#   MYVPN_HOST=82.148.226.31 [MYVPN_PANEL_PORT=... MYVPN_PANEL_PATH=... MYVPN_PANEL_TOKEN=...] ./xui-api.sh ...
# Падает с кодом 1, если ответ пустой/не JSON — чтобы вызывающие скрипты
# не продолжали работу с «тихо пустым» результатом.
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
METHOD="${1:?usage: xui-api.sh METHOD PATH [payload.json]}"
APIPATH="${2:?path required}"
PAYLOAD="${3:-}"
DEFAULT_HOST=$(python3 -c "import json;print(json.load(open('$DIR/secrets/server.json'))['host'])")
CFG="$DIR/secrets/panel.json"
if [ -n "${MYVPN_HOST:-}" ] && [ -f "$DIR/secrets/panel-$MYVPN_HOST.json" ]; then
  CFG="$DIR/secrets/panel-$MYVPN_HOST.json"
fi
if [ -n "${MYVPN_HOST:-}" ] && [ "$MYVPN_HOST" != "$DEFAULT_HOST" ] \
   && [ "$CFG" = "$DIR/secrets/panel.json" ] && [ -z "${MYVPN_PANEL_TOKEN:-}" ]; then
  echo "[xui-api] для $MYVPN_HOST нет secrets/panel-$MYVPN_HOST.json и не задан MYVPN_PANEL_TOKEN" >&2
  exit 1
fi
TOKEN="${MYVPN_PANEL_TOKEN:-$(python3 -c "import json;print(json.load(open('$CFG'))['api_token'])")}"
PORT="${MYVPN_PANEL_PORT:-$(python3 -c "import json;print(json.load(open('$CFG'))['panel_port'])")}"
BASE="${MYVPN_PANEL_PATH:-$(python3 -c "import json;d=json.load(open('$CFG'));print(d['panel_path'])")}"
URL="http://127.0.0.1:${PORT}/${BASE}${APIPATH}"

call_api() {
  if [ -n "$PAYLOAD" ]; then
    "$DIR/rssh.sh" -f "$PAYLOAD" "cat > /tmp/xui-payload.json" >/dev/null 2>&1 || return 1
    local ctype="application/json"
    local data="@/tmp/xui-payload.json"
    case "$PAYLOAD" in
      *.form) ctype="application/x-www-form-urlencoded"; data="@/tmp/xui-payload.json" ;;
    esac
    "$DIR/rssh.sh" "curl -s --max-time 30 -H 'Authorization: Bearer ${TOKEN}' -H 'Content-Type: ${ctype}' -X ${METHOD} '${URL}' -d ${data}; rm -f /tmp/xui-payload.json"
  else
    "$DIR/rssh.sh" "curl -s --max-time 30 -H 'Authorization: Bearer ${TOKEN}' -X ${METHOD} '${URL}'"
  fi
}

OUT=""
for attempt in 1 2 3; do
  OUT=$(call_api 2>/dev/null)
  OUT=$(printf '%s\n' "$OUT" | grep -v '^Warning: Permanently added')
  if printf '%s' "$OUT" | python3 -c "import json,sys; json.loads(sys.stdin.read())" 2>/dev/null; then
    printf '%s\n' "$OUT"
    exit 0
  fi
  echo "[xui-api] попытка $attempt: пустой/битый ответ от панели" >&2
  sleep 2
done

echo "[xui-api] ОШИБКА: панель не ответила корректным JSON на ${METHOD} ${APIPATH}" >&2
echo "[xui-api] проверьте: ./rssh.sh 'systemctl is-active x-ui; curl -s -o /dev/null -w \"%{http_code}\" http://127.0.0.1:${PORT}/${BASE}/'" >&2
printf '%s\n' "$OUT" >&2
exit 1
