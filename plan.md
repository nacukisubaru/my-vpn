# Plan: TUN, DNS, маршрутизация

## TL;DR

- **Рабочий режим — proxy (TUN OFF, Split ON).** YouTube, Instagram, Discord,
  Pinterest, Speedtest — 200; 5 МБ скачивается; ChatGPT обычно 200, но иногда
  000 (сервер/Cloudflare, не маршрут). DeepSeek идёт напрямую.
- **TUN после отката эксперимента с DNS-прокси нестабилен**: Instagram
  получает `127.0.0.1`, Pinterest/Speedtest/LinkedIn/5 МБ могут висеть.
  Поэтому TUN выключен по умолчанию.
- **Эксперимент с локальным DNS-прокси откачен** и сохранён в
  `.opencode/backups/2026-11-15-dnsproxy/`. TUN-наработки — в
  `.opencode/backups/2026-11-15-rollback-tun/`. К ним вернёмся отдельно.

## Что сделано и работает

### Proxy-режим (TUN OFF)

- `vpn-smart.sh` поднимает Xray, системный HTTP/SOCKS-прокси; Connect/Disconnect
  в GUI — без пароля.
- `tools/build-smart.py`: `domainStrategy: AsIs`, без Xray-DNS; домен уходит
  на сервер, сервер резолвит сам. Это убрало зависания proxy-режима.
- Проверка туннеля больше не блокирует запуск: YouTube/один сайт может
  ответить 000, прокси всё равно включается.
- Убрано пересечение `speedtest.net` в proxy и direct: direct-правило
  заворачивало Speedtest напрямую. Теперь engine и build-smart чистят
  пересечения.
- GUI: редактор proxy/direct-списков, `+`/`−`, сохранение, взаимное
  исключение TUN/proxy, TUN перезапускается при Connect.
- Helper: один раз `install-helper.sh`, дальше `sudo -n` без пароля.
- `vpn-smart.sh` делает до 5 попыток занять 1080 после старого Xray.

### TUN (не включать)

- MTU 1280, IPv6 off на время TUN, QUIC/UDP 443 reject, sniff timeout 3s,
  Telegram IP-диапазоны в proxy.
- YouTube/превью/Discord в TUN часто работают, но DNS-проблема остаётся:
  локальный DNS отдаёт `127.0.0.1` для Instagram и может подменять IP.
- TUN split/full тесты: часть сайтов 200, часть 000/висит. Поэтому TUN OFF.

## P0 — следующая итерация

### 0.1. DNS для TUN

Нужен локальный DNS-прокси (идея пользователя):

- proxy-домены сразу через Xray/DoH, без роутера;
- direct/локальные — через роутер;
- если роутер отдал `127.0.0.1`/`0.0.0.0`/`::1` — домен в blocked-list и
  дальше только через Xray;
- retry при обрыве DoH;
- кэш IP с TTL 5 минут–24 часа;
- ограничение параллельных DoH-запросов (4) и дедупликация по домену,
  иначе macOS при старте заваливает Xray десятками запросов.

Экспериментальная реализация лежит в
`.opencode/backups/2026-11-15-dnsproxy/dnsproxy.py`; её нужно доделать и
протестировать отдельно, не смешивая с рабочим proxy-режимом.

### 0.2. TUN split/full

После DNS-прокси проверить:

- split: Instagram, YouTube, Discord, ChatGPT, Pinterest, Speedtest, 5 МБ;
- full: те же + Ozon/DeepSeek (в full они тоже через proxy);
- переключение TUN/Split/Connect/Disconnect без зависших процессов;
- `pgrep -fl 'xray|sing-box'` после Disconnect — пусто.

## P1 — важные проблемы

### 1.1. DNS-утечка и блокировки

Сейчас в proxy-режиме DNS для direct-доменов идёт через роутер, для proxy
домен уходит на сервер. В TUN DNS пока локальный. Если DNS заблокирует домен,
TUN не получит IP; нужен remote DNS/fallback.

### 1.2. CDN/IP mismatch

Локальный DNS даёт CDN-IP для РФ; сервер в UK может до него не достучаться.
В proxy-режиме домен уходит на сервер и резолвится там — работает. В TUN
проверить после DNS-прокси.

### 1.3. IPv6

TUN только IPv4; на время TUN IPv6 отключается на Wi-Fi и восстанавливается.
AAAA/HTTPS-ответы лучше не отдавать (в DNS-прокси это учтено).

### 1.4. MTU

Путь до `82.148.226.31` не держит 1452/1472; TUN MTU 1280. В proxy-режиме
MTU не влияет.

### 1.5. QUIC/UDP

UDP/443 для proxy-доменов отклоняется (`reject`, `no_drop`), браузер
откатывается на TCP. Discord voice использует UDP на других портах —
проверить отдельно.

### 1.6. Другие VPN-клиенты

`DedProxy` (CyberHaven) и другие VPN при подключении конфликтуют: TUN не
стартует, порт 1080 занят. Перед тестами отключать все другие VPN.

### 1.7. Claude / LinkedIn

- `claude.ai` — 403/Cloudflare, не маршрут.
- `www.linkedin.com` — 403 (Cloudflare), `linkedin.com` — 200.

## P2 — позже

- TUN full как основной режим.
- iOS: SwiftUI + NetworkExtension + Xray-core.
- Автообновление helper без пароля (сейчас один раз на версию кода).

## Тестовая матрица

| Проверка | Proxy split | Proxy full | TUN split | TUN full |
|---|---|---|---|---|
| YouTube | 200 | 200 | 200 | 200 |
| Instagram | 200 | 200 | 000 (DNS) | 000 (DNS) |
| Discord | 200 | 200 | 200 | 200 |
| ChatGPT | 200/000 | 200 | 403/000 | 000 |
| Pinterest | 200 | 200 | 000 | 000 |
| Speedtest | 200 | 200 | 000 | 200 |
| Ozon | direct 307 | proxy 307 | direct 307 | 000 |
| DeepSeek | direct 401 | proxy 401 | direct 401 | direct 401 |
| 5 МБ | OK | OK | 000/медленно | 000 |
| LinkedIn root | 200 | 200 | 000 | 200 |

Proxy-тесты выполнены через HTTP 1081 и SOCKS 1080; системный прокси
включался (`scutil --proxy` HTTP/HTTPS/SOCKS = 1).

## Откат и бэкапы

- `.opencode/backups/2026-11-15-dnsproxy/` — DNS-прокси, engine с dnsproxy,
  plan на момент эксперимента.
- `.opencode/backups/2026-11-15-rollback-tun/` — engine/test-конфиги TUN
  после отката DNS-прокси (для следующей итерации).
- `.opencode/` добавлен в `.gitignore`.

## Команды

```bash
# proxy-режим (рабочий)
./vpn-smart.sh
./vpn-smart.sh --off

# один раз для TUN/helper
sudo ./client/guard/install-helper.sh

# TUN-тесты (после доработки DNS; сейчас ожидаемо падают)
./client/guard/test-mac.sh
./client/guard/test-mac.sh --full
```
