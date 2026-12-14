#!/bin/bash
# Шаг 1: базовая подготовка сервера.
# пакеты, BBR, firewall (порт SSH открывается ДО включения firewall).
# Поддерживаются Debian/Ubuntu (apt + ufw) и RHEL-семейство (dnf + firewalld).
set -euo pipefail
source "$(dirname "$0")/../lib.sh"

step "1/6 базовая подготовка"

info "определяю ОС"
detect_platform || die "нет SSH-доступа к $S_USER@$S_HOST"
ok "$OS_ID $OS_VER (пакеты: $PKG_FAMILY, firewall: $FW)"

info "обновляю списки пакетов"
case "$PKG_FAMILY" in
  apt)
    srv 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq' >/dev/null 2>&1 \
      || die "apt-get update не удался"
    ok "apt-get update"
    ;;
  rpm)
    srv 'if command -v dnf >/dev/null 2>&1; then dnf makecache -y -q; else yum makecache -y -q; fi' \
      >/dev/null 2>&1 || die "dnf makecache не удался"
    ok "dnf makecache"
    ;;
  *)
    die "неизвестный пакетный менеджер на сервере"
    ;;
esac

info "устанавливаю пакеты"
case "$PKG_FAMILY" in
  apt)
    info "  curl socat cron ufw sqlite3 ca-certificates openssl"
    srv 'export DEBIAN_FRONTEND=noninteractive; apt-get install -y -qq \
         curl socat cron ufw sqlite3 ca-certificates openssl' >/dev/null 2>&1 \
      || die "не удалось установить пакеты"
    ;;
  rpm)
    info "  curl socat cronie sqlite ca-certificates openssl firewalld"
    srv 'if command -v dnf >/dev/null 2>&1; then PM=dnf; else PM=yum; fi
         $PM install -y -q curl socat cronie sqlite ca-certificates openssl firewalld' \
      >/dev/null 2>&1 || die "не удалось установить пакеты"
    ;;
esac
ok "пакеты установлены"

# после установки пакетов firewall мог появиться — определяем заново
detect_platform || die "не удалось определить firewall"
info "настраиваю firewall (${FW})"
case "$FW" in
  firewalld)
    # Не сбрасываем правила: на сервере может быть чужая конфигурация,
    # а SSH по умолчанию уже разрешён в зоне public.
    SSH_PORT=${S_SSH_PORT:-22}
    srv "systemctl enable --now firewalld >/dev/null 2>&1
         firewall-cmd --permanent --add-port=${SSH_PORT}/tcp >/dev/null
         firewall-cmd --reload >/dev/null" >/dev/null 2>&1 \
      || die "не удалось настроить firewalld"
    ok "firewalld включён, SSH (${SSH_PORT}/tcp) разрешён"
    ;;
  ufw)
    # ВАЖНО: SSH открываем ПЕРВЫМ, иначе ufw обрежет доступ к серверу
    SSH_PORT=${S_SSH_PORT:-22}
    srv "ufw --force reset >/dev/null 2>&1 || true
         ufw default deny incoming >/dev/null
         ufw default allow outgoing >/dev/null
         ufw allow ${SSH_PORT}/tcp >/dev/null
         ufw --force enable >/dev/null 2>&1 || true" >/dev/null 2>&1 \
      || die "не удалось настроить ufw"
    ok "ufw включён, SSH (${SSH_PORT}/tcp) разрешён"
    ;;
  *)
    die "на сервере не найден ни firewalld, ни ufw"
    ;;
esac

info "включаю BBR (ускорение TCP)"
srv 'modprobe tcp_bbr 2>/dev/null || true
     printf "net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n" > /etc/sysctl.d/99-vpn.conf
     sysctl --system >/dev/null 2>&1 || true' >/dev/null 2>&1
CC=$(srv 'sysctl -n net.ipv4.tcp_congestion_control' | tr -d '\r')
[ "$CC" = "bbr" ] && ok "congestion control: bbr" || warn "bbr не применился (осталось $CC) — не критично"

# контрольная проверка, что SSH ещё жив после настройки firewall
srv 'true' || die "SSH перестал отвечать после настройки firewall — проверьте консоль хостера"
ok "SSH доступен после настройки firewall"

info "очищаю временные файлы"
srv 'rm -f /root/install-3x-ui.sh' >/dev/null 2>&1 || true
ok "готово"
