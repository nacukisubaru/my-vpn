#!/bin/bash
set -u
cd /work || exit 1
ENGINE="python3 client/guard/engine.py"
CFG="client/guard/test-config.json"
WD="/tmp/myvpn"
XRAY=/usr/local/bin/xray
SB=/usr/local/bin/sing-box

echo "=== check ==="
$ENGINE check --mode tun --config "$CFG" --workdir "$WD" --xray "$XRAY" --sing-box "$SB" || exit 1

cleanup() {
  $ENGINE stop --workdir "$WD"
  echo "=== engine log ==="
  tail -30 "$WD/engine.log" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

echo "=== start TUN ==="
$ENGINE start --mode tun --config "$CFG" --workdir "$WD" --xray "$XRAY" --sing-box "$SB" || exit 1
sleep 3
echo "=== routes ==="
ip route 2>/dev/null | head -10
echo "=== proxy ip (ipify.org) ==="
curl -s --max-time 20 https://api.ipify.org; echo
echo "=== direct ip (ifconfig.me) ==="
curl -s --max-time 20 https://ifconfig.me/ip; echo
echo "=== youtube ==="
curl -s -o /dev/null --max-time 30 -w "http=%{http_code} bytes=%{size_download} time=%{time_total}s\n" https://www.youtube.com
echo "=== 5 MB Cloudflare ==="
curl -s -o /dev/null --max-time 60 -w "http=%{http_code} bytes=%{size_download} speed=%{speed_download}B/s time=%{time_total}s\n" "https://speed.cloudflare.com/__down?bytes=5000000"
echo "=== stability 204 ==="
ok=0
for i in 1 2 3 4 5; do
  c=$(curl -s -o /dev/null --max-time 15 -w "%{http_code}" https://www.gstatic.com/generate_204)
  [ "$c" = 204 ] && ok=$((ok+1))
done
echo "$ok/5"
