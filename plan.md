# Plan / known issues

## Статус

- Xray через SOCKS/системный прокси **работает**: YouTube, Google, Wikipedia,
  Pinterest, Speedtest, 5 МБ скачиваются.
- TUN split: YouTube и `ifconfig.me` работают; `api.ipify.org` молчит
  (Cloudflare/домен, не показатель туннеля).
- TUN full: браузер открывает Google/YouTube/Wikipedia, но Pinterest/Speedtest —
  нет; Discord грузит интерфейс, но не каналы; OpenCode/API под TUN отваливается.
- Split-режим: пользователь проверял IP через `ifconfig.me` — это **direct-домен**
  (`rules-direct.txt`), поэтому он и показывает реальный IP. Для проверки VPN в
  split нужен proxy-домен (`ipinfo.io` добавлен в тест) или YouTube.

## Сделать

### 1. Подключение без пароля (сейчас)

- `client/guard/install-helper.sh` — один раз с `sudo`:
  - ставит root-owned копию `engine.py`, `.tools/xray`, `.tools/sing-box` в
    `/usr/local/lib/myvpn/` (чтобы sudo-helper не запускал user-writable код);
  - helper `/usr/local/sbin/myvpn-helper start <config> | stop | status`;
  - sudoers `%admin NOPASSWD` только для helper.
- GUI TUN Connect/Disconnect и `test-mac.sh` используют `sudo -n helper`.
- Первый раз нужен пароль для установки helper; потом — без пароля.

### 2. Full TUN и браузер

- Full TUN переведён на **системный DNS (роутер)**: TUN больше не перехватывает
  DNS, TCP идёт через VPN. Проверить Pinterest/Speedtest/Discord/OpenCode.
- Если сайты всё ещё не открываются — проверить:
  - QUIC/UDP: Xray SOCKS/VLESS UDP; при необходимости блокировать QUIC и
    заставить TCP fallback;
  - MTU (1500) и IPv6;
  - системный прокси, оставшийся от proxy-режима: при TUN Connect вызывать
    `vpn-smart.sh --off`.

### 3. Split

- В split DNS перехватывается TUN (`198.18.0.1`), remote DNS TCP через proxy,
  direct DNS — шлюз. `api.ipify.org` пустой — разобраться с remote DNS.
- Проверить split через `https://ipinfo.io/ip` (добавлен в proxy-список теста),
  а не через `ifconfig.me` (direct).
- Возможно, для split оставить системный DNS и проксировать только TCP, как в
  full; тогда исправится молчащий proxy-IP.

### 4. Discord / OpenCode под TUN

- Discord: каналы используют WebSocket/TCP + UDP voice; проверить UDP через
  Xray/SOCKS; интерфейс грузится из кэша.
- OpenCode/API: добавить в исключения TUN текущие IP `api.deepseek.com`,
  `platform.deepseek.com`, `chat.deepseek.com` (host-маршруты через en0).
  Сделано в `engine.py` (`exclude_hosts`), проверить при новом подключении.
- Если IP API меняются — резолвить их при каждом старте и добавлять host-route.

### 5. GUI

- TUN (все приложения, admin/helper) — основной режим.
- Proxy (системный прокси, без admin) — fallback для браузера.
- Галочка Split; при переключении режимов выключать другой (TUN ↔ proxy).
- Проверять/показывать статус, не оставлять system proxy после TUN.

### 6. iOS (позже)

- SwiftUI + NetworkExtension (`NEPacketTunnelProvider`), Xray-core внутри
  расширения; sing-box Reality этого сервера не подходит.
- Нужны Xcode, Apple Developer account, provisioning/подпись.
- Формат конфига/списки доменов уже переносимые.

## Тесты

```bash
# TUN split (после helper — без пароля)
sudo ./client/guard/test-mac.sh

# TUN full
sudo ./client/guard/test-mac.sh --full

# ядро в Docker, host не трогаем
./client/guard/test-docker.sh
```
