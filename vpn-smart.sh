#!/bin/bash
# Умный VPN для Mac: через туннель идут только домены из data/rules-proxy.txt,
# всё остальное — напрямую. Без sudo: Xray + системный прокси macOS.
#
#   ./vpn-smart.sh          # запустить (SOCKS 1080 + HTTP 1081)
#   ./vpn-smart.sh --check  # проверить конфиг, ничего не запускать
#   ./vpn-smart.sh --off    # выключить прокси и Xray
#
# Конфиг: client/config-smart-82.json (собирается tools/build-smart.py).
set -uo pipefail
# GUI/launchd: soft nofile 256; Xray/CDN нужен запас.
ulimit -n 1048576 2>/dev/null || ulimit -n 65536 2>/dev/null || true
cd "$(dirname "$0")"
XRAY=".tools/xray"
CFG="client/config-smart-82.json"
PIDFILE="/tmp/vpn-smart.pid"
LOG="/tmp/vpn-smart.log"
SOCKS_PORT=1080
HTTP_PORT=1081

active_service() {
  local dev svc cand
  dev=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  if [ -n "$dev" ]; then
    svc=$(networksetup -listnetworkserviceorder 2>/dev/null \
          | awk -v d="Device: $dev)" 'index($0, d) {print prev} {prev=$0}' \
          | tail -1 | sed 's/^([0-9]*) //')
  fi
  # Если default route ушёл в utun (другой VPN/TUN), берём физический сервис.
  if [ -z "${svc:-}" ]; then
    for cand in Wi-Fi Ethernet; do
      if networksetup -listallnetworkservices 2>/dev/null | grep -qx "$cand"; then
        svc="$cand"; break
      fi
    done
  fi
  [ -z "${svc:-}" ] && return 1
  printf '%s\n' "$svc"
}

proxy_off() {
  local s
  s=$(active_service) || return 0
  networksetup -setwebproxystate "$s" off 2>/dev/null
  networksetup -setsecurewebproxystate "$s" off 2>/dev/null
  networksetup -setsocksfirewallproxystate "$s" off 2>/dev/null
}

download_xray() {
  [ -x "$XRAY" ] && return 0
  echo "== скачиваю Xray-core =="
  mkdir -p .tools
  case "$(uname -m)" in
    arm64)  A=Xray-macos-arm64-v8a.zip ;;
    x86_64) A=Xray-macos-64.zip ;;
    *) echo "неизвестная архитектура"; exit 1 ;;
  esac
  curl -fsSL -o /tmp/x.zip "https://github.com/XTLS/Xray-core/releases/download/v26.10.31/$A" || exit 1
  unzip -oq /tmp/x.zip -d .tools && rm -f /tmp/x.zip && chmod +x "$XRAY"
}

if [ "${1:-}" = "--off" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null && echo "Xray остановлен"
    rm -f "$PIDFILE"
  fi
  proxy_off
  echo "системные прокси выключены"
  exit 0
fi

download_xray

echo "== собираю конфиг =="
if [ -n "${MYVPN_CONFIG:-}" ]; then
  python3 tools/build-smart.py --config "$MYVPN_CONFIG" || exit 1
else
  python3 tools/build-smart.py || exit 1
fi

if [ "${1:-}" = "--check" ]; then
  echo "== проверка конфига =="
  if "$XRAY" run -c "$CFG" -test >/dev/null 2>&1; then
    echo "✅ конфиг валиден"
    exit 0
  fi
  echo "❌ конфиг невалиден:"
  "$XRAY" run -c "$CFG" -test 2>&1 | tail -20
  exit 1
fi

for p in "$SOCKS_PORT" "$HTTP_PORT"; do
  if nc -z 127.0.0.1 "$p" 2>/dev/null; then
    echo "❌ порт $p уже занят (другой VPN-клиент?). Закрой его и повтори."
    exit 1
  fi
done

DEF_IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
case "${DEF_IF:-}" in
  utun*)
    echo "⚠️  default route сейчас через $DEF_IF — это TUN другого VPN."
    echo "   Полностью закрой v2RayTun/Hiddify, иначе маршруты и прокси будут конфликтовать."
    echo
    ;;
esac

CONFLICT=$(ps -eo comm | grep -iE "v2raytun|hiddify|streisand|nekoray|outline" | head -3)
if [ -n "$CONFLICT" ]; then
  echo "⚠️  запущены другие VPN-клиенты — возможен конфликт:"
  echo "$CONFLICT" | sed 's/^/     /'
  echo "   лучше закрыть их перед запуском."
  echo
fi

cleanup() {
  kill "${XPID:-0}" 2>/dev/null
  rm -f "$PIDFILE"
  proxy_off
  echo
  echo "== Xray остановлен, системные прокси выключены =="
}
trap cleanup EXIT INT TERM

echo "== запускаю Xray =="
OK=0
for attempt in 1 2 3 4 5; do
  "$XRAY" run -c "$CFG" > "$LOG" 2>&1 &
  XPID=$!
  echo "$XPID" > "$PIDFILE"
  for _ in $(seq 1 30); do
    nc -z 127.0.0.1 "$SOCKS_PORT" 2>/dev/null && { OK=1; break; }
    sleep 0.5
  done
  [ "$OK" = "1" ] && break
  echo "   Xray не занял 1080 (попытка $attempt), жду освобождения порта…"
  kill "$XPID" 2>/dev/null || true
  rm -f "$PIDFILE"
  sleep 2
done
if [ "$OK" != "1" ]; then
  echo "❌ Xray не поднял SOCKS. Лог:"
  tail -20 "$LOG"
  exit 1
fi

echo "== проверка туннеля =="
# YouTube/один сайт не должен блокировать весь proxy-режим: проверяем
# нейтральный gstatic с коротким таймаутом и включаем прокси в любом случае.
CODE=$(curl -s -o /dev/null --max-time 8 --socks5-hostname "127.0.0.1:$SOCKS_PORT" \
  -w "%{http_code}" https://www.gstatic.com/generate_204)
if [ "$CODE" = "204" ]; then
  echo "   туннель: OK"
else
  echo "⚠️  проверка туннеля вернула http=$CODE — включаю прокси всё равно"
fi

SVC=$(active_service) || { echo "❌ не удалось определить активный сетевой сервис"; exit 1; }
echo "== включаю системный прокси ($SVC) =="
networksetup -setwebproxy "$SVC" 127.0.0.1 "$HTTP_PORT" >/dev/null 2>&1
networksetup -setsecurewebproxy "$SVC" 127.0.0.1 "$HTTP_PORT" >/dev/null 2>&1
networksetup -setsocksfirewallproxy "$SVC" 127.0.0.1 "$SOCKS_PORT" >/dev/null 2>&1
networksetup -setwebproxystate "$SVC" on >/dev/null 2>&1
networksetup -setsecurewebproxystate "$SVC" on >/dev/null 2>&1
networksetup -setsocksfirewallproxystate "$SVC" on >/dev/null 2>&1
echo "   HTTP 127.0.0.1:$HTTP_PORT, SOCKS 127.0.0.1:$SOCKS_PORT"

echo
echo "══════════════════════════════════════════════════════"
echo " ГОТОВО. Через VPN идут только домены из data/rules-proxy.txt"
echo " (YouTube, Google, соцсети, AI, разработка, медиа)."
echo " Остальное — напрямую, без туннеля."
echo
echo " Проверка: открой YouTube. ifconfig.me должен показать"
echo " реальный IP, а не 82.148.226.31."
echo
echo " Ctrl+C — выключить VPN и вернуть прокси."
echo "══════════════════════════════════════════════════════"
wait "$XPID"
