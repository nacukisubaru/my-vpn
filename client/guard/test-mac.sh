#!/bin/bash
# Одноразовый тест TUN на Mac.
# После `sudo ./client/guard/install-helper.sh` запускается БЕЗ пароля:
#   ./client/guard/test-mac.sh [--full]
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1
CFG="$ROOT/client/guard/mac-test-config.json"
if [ "${1:-}" = "--full" ]; then CFG="$ROOT/client/guard/mac-test-full.json"; fi
WD="/tmp/myvpn"
CHECK_WD="/tmp/myvpn-check"
LOG="$WD/mac-test.log"
HELPER="/usr/local/sbin/myvpn-helper"
mkdir -p "$WD" "$CHECK_WD"
echo "=== test $(date) ===" | tee -a "$LOG"

if [ "$(id -u)" = "0" ]; then
  CHECK=(python3 "$ROOT/client/guard/engine.py" check --mode tun --config "$CFG" --workdir "$CHECK_WD" --xray "$ROOT/.tools/xray" --sing-box "$ROOT/.tools/sing-box")
  START=(python3 "$ROOT/client/guard/engine.py" start --mode tun --config "$CFG" --workdir "$WD" --xray "$ROOT/.tools/xray" --sing-box "$ROOT/.tools/sing-box")
  STOP_CMD="python3 '$ROOT/client/guard/engine.py' stop --workdir '$WD'"
elif [ -x "$HELPER" ] && sudo -n "$HELPER" status >/dev/null 2>&1; then
  CHECK=(python3 "$ROOT/client/guard/engine.py" check --mode tun --config "$CFG" --workdir "$CHECK_WD" --xray "$ROOT/.tools/xray" --sing-box "$ROOT/.tools/sing-box")
  START=(sudo -n "$HELPER" start "$CFG")
  STOP_CMD="sudo -n '$HELPER' stop"
else
  echo "helper не установлен. Один раз выполни:"
  echo "  sudo $ROOT/client/guard/install-helper.sh"
  echo "После этого тест и GUI работают без пароля."
  exit 1
fi

cat > /tmp/myvpn-stop.sh <<EOF
#!/bin/bash
$STOP_CMD
EOF
chmod 755 /tmp/myvpn-stop.sh

stop_engine() { bash /tmp/myvpn-stop.sh >>"$LOG" 2>&1 || true; }

nohup bash -c "sleep 180; echo 'watchdog stop \$(date)' >> '$LOG'; bash /tmp/myvpn-stop.sh >> '$LOG' 2>&1" >/dev/null 2>&1 &
WATCH=$!
disown "$WATCH" 2>/dev/null || true
cleanup() { kill "$WATCH" 2>/dev/null || true; stop_engine; }
trap cleanup EXIT INT TERM

{
  echo "=== check ==="
  "${CHECK[@]}" || exit 1
  echo "=== start TUN ==="
  "${START[@]}" || exit 1
  sleep 3
  echo "=== routes ==="
  netstat -rn -f inet 2>/dev/null | head -20
  echo "=== DNS ==="
  scutil --dns 2>/dev/null | grep nameserver | head -6
  echo "=== ping 1.1.1.1 ==="
  ping -c 3 -W 1000 1.1.1.1 2>&1 | tail -3
  echo "=== proxy ip (ipinfo.io) ==="
  curl -s --max-time 15 https://ipinfo.io/ip; echo
  echo "=== proxy ip (api.ipify.org) ==="
  curl -s --max-time 15 https://api.ipify.org; echo
  echo "=== direct ip (ifconfig.me) ==="
  curl -s --max-time 15 https://ifconfig.me/ip; echo
  echo "=== YouTube ==="
  curl -s -o /dev/null --max-time 25 -w "http=%{http_code} bytes=%{size_download} time=%{time_total}s\n" https://www.youtube.com
  echo "=== Pinterest ==="
  curl -s -o /dev/null --max-time 25 -w "http=%{http_code} bytes=%{size_download} time=%{time_total}s\n" https://www.pinterest.com
  echo "=== Speedtest ==="
  curl -s -o /dev/null --max-time 25 -w "http=%{http_code} bytes=%{size_download} time=%{time_total}s\n" https://www.speedtest.net
  echo "=== 5 MB Cloudflare ==="
  curl -s -o /dev/null --max-time 60 -w "http=%{http_code} bytes=%{size_download} speed=%{speed_download}B/s time=%{time_total}s\n" "https://speed.cloudflare.com/__down?bytes=5000000"
  echo "=== engine log tail ==="
  tail -30 "$WD/engine.log" 2>/dev/null || true
} 2>&1 | tee -a "$LOG"
