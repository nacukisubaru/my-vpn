# MyVPN — нативный клиент macOS

Системный TUN-клиент с маршрутизацией: через VPN идут только домены из списка
**proxy**, остальное — напрямую. UI — AppKit (menu bar + окно), без Electron.

## Архитектура

```text
приложение -> TUN (sing-box) -> SOCKS 127.0.0.1:1080 (Xray) -> VLESS/Reality -> сервер
```

- **Xray** делает Reality/VLESS (он с этим сервером работает).
- **sing-box** отвечает только за TUN, DNS и выбор доменов; к серверу он не ходит.
  Это обходит несовместимость sing-box 1.14 с Reality этого сервера.
- `client/guard/engine.py` собирает конфиги, запускает/останавливает процессы.

## Сборка и запуск

```bash
# собрать и установить в /Applications
make gui-install

# запуск из Finder / Spotlight / Launchpad
open /Applications/MyVPN.app
```

`make gui` только собирает `client/guard/gui/MyVPN.app`.
Приложение unsigned — macOS может попросить открыть через правый клик → Open.
TUN один раз требует `sudo ./client/guard/install-helper.sh`, дальше Connect
идёт без пароля.

## Что в окне

- слева меню **Подключение** и **Настройки**;
- большая круглая кнопка: серая — off, жёлтая — подключение, зелёная — on,
  красная — ошибка;
- под кнопкой список VLESS-конфигов (импорт из буфера, удаление, выбор);
- в **Настройках** — TUN/Split/Bypass LAN и списки proxy/direct с `+`/`−`.
  Изменения сохраняются сразу; если VPN подключён, подключение перезапускается.
- **Connect / Disconnect** — запуск/остановка TUN (admin).

Конфиг сохраняется в `~/Library/Application Support/MyVPN/config.json`.
Лог: `/tmp/myvpn/engine.log`.

## Важно

- **Один VPN за раз.** Если DedProxy/v2RayTun/Hiddify уже подключены, engine
  откажется запускаться и покажет список. Сначала отключи другой VPN.
- При Connect весь системный трафик уходит в TUN. Если что-то сломается,
  нажми Disconnect (нужен admin) или закрой приложение — оно остановит TUN.
- Это доменная маршрутизация, не per-app. Приложения, которые игнорируют TUN,
  не покрываются.

## Docker-тест ядра

```bash
./client/guard/test-docker.sh
```

Тест поднимает TUN **внутри privileged-контейнера** (`/dev/net/tun`), не трогая
сеть Mac. Проверено:

- proxy-домен `api.ipify.org` → `82.148.226.31` (VPN);
- direct-домен `ifconfig.me` → реальный IP;
- YouTube — 928 КБ за 1.9 с;
- 5 МБ Cloudflare — 5 МБ за 8.5 с;
- стабильность 204 — 5/5.

## iOS (потом)

Сейчас выбран нативный Swift, чтобы можно было сделать iOS-версию:

- общий JSON-формат конфига и списки доменов;
- на iOS нужен **NetworkExtension** (`NEPacketTunnelProvider`) + Xray-core внутри
  расширения; sing-box для Reality этого сервера не подходит;
- нужны Xcode, Apple Developer account, provisioning и подпись;
- в текущем окружении Xcode нет (только Command Line Tools), поэтому iOS
  откладываем. Модель конфига и правила уже переносимые.

## Файлы

| Файл | Назначение |
|---|---|
| `client/guard/engine.py` | ядро: конфиги, start/stop/check |
| `client/guard/gui/MyVPN.swift` | AppKit UI |
| `client/guard/gui/build.sh` | сборка `.app` |
| `client/guard/gui/install-app.sh` | сборка и установка в `/Applications` |
| `client/guard/Dockerfile` | тестовый Linux-образ (Xray + sing-box) |
| `client/guard/test-docker.sh` | изолированный TUN-тест |
| `client/guard/test-config.json` | конфиг для Docker-теста |
