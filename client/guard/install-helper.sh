#!/bin/bash
# Один раз с sudo: ставит root-owned helper, чтобы TUN запускался без пароля.
#   sudo ./client/guard/install-helper.sh
set -euo pipefail
if [ "$(id -u)" != "0" ]; then
  echo "нужен root: sudo $0"
  exit 1
fi
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="/usr/local/lib/myvpn"
HELPER="/usr/local/sbin/myvpn-helper"

mkdir -p "$DEST/client/guard" "$DEST/client" "$DEST/data" "$DEST/.tools" /usr/local/sbin /etc/sudoers.d
install -m 755 "$ROOT/client/guard/engine.py" "$DEST/client/guard/engine.py"
install -m 755 "$ROOT/.tools/xray" "$DEST/.tools/xray"
install -m 755 "$ROOT/.tools/sing-box" "$DEST/.tools/sing-box"
install -m 644 "$ROOT/data/rules-proxy.txt" "$DEST/data/rules-proxy.txt"
install -m 644 "$ROOT/data/rules-direct.txt" "$DEST/data/rules-direct.txt"
if [ -f "$ROOT/client/vless-smart.txt" ]; then
  install -m 644 "$ROOT/client/vless-smart.txt" "$DEST/client/vless-smart.txt"
fi

cat > "$HELPER" <<HELPER_EOF
#!/bin/bash
set -u
DEST="$DEST"
case "\${1:-}" in
  start)
    CONFIG="\${2:-}"
    [ -n "\$CONFIG" ] || { echo "usage: \$0 start <config>"; exit 1; }
    exec /usr/bin/python3 "\$DEST/client/guard/engine.py" start --mode tun \\
      --config "\$CONFIG" --workdir /tmp/myvpn \\
      --xray "\$DEST/.tools/xray" --sing-box "\$DEST/.tools/sing-box"
    ;;
  stop)
    exec /usr/bin/python3 "\$DEST/client/guard/engine.py" stop --workdir /tmp/myvpn
    ;;
  status)
    exec /usr/bin/python3 "\$DEST/client/guard/engine.py" status --workdir /tmp/myvpn
    ;;
  *)
    echo "usage: \$0 start <config> | stop | status"
    exit 1
    ;;
esac
HELPER_EOF
chmod 755 "$HELPER"

cat > /etc/sudoers.d/myvpn <<'SUDO_EOF'
%admin ALL=(root) NOPASSWD: /usr/local/sbin/myvpn-helper start *, /usr/local/sbin/myvpn-helper stop, /usr/local/sbin/myvpn-helper status
SUDO_EOF
chmod 440 /etc/sudoers.d/myvpn
visudo -cf /etc/sudoers.d/myvpn >/dev/null || {
  rm -f /etc/sudoers.d/myvpn
  echo "ошибка sudoers; правило удалено"
  exit 1
}

echo "helper установлен: $HELPER"
echo "sudoers: /etc/sudoers.d/myvpn"
echo "Теперь TUN запускается без пароля: sudo -n $HELPER start <config>"
