# my-vpn — конфигурация проекта

Локальный файл для агентов. В git не попадает. Только доступы: какие файлы и
переменные нужны, адрес стенда и способ входа. Правила и особенности проекта — в
`.opencode/project-rules.md`.

## Доступы

| Что | Где | Для чего |
|---|---|---|
| SSH к серверу | `secrets/server.json` | `rssh.sh`, provision, ротация |
| 3x-ui API | `secrets/panel.json` | панель, inbounds, клиенты |
| VPN-профили | `secrets/vpn.json` | сгенерированные ссылки и конфиги |
| Тестовый клиент | `docker` + `vpn-test-client` | `test-tunnel.sh`, `test-both.sh` |

- Адрес стенда: хост из `secrets/server.json` (в коде есть старые константы
  `82.148.226.31` — сверять с `secrets/server.json`).
- Пользователь/ожидаемый id: не применимо, это ops-репозиторий, не Bitrix.
- Вход: SSH по данным из `secrets/server.json`; пароли и ключи не печатать.
- `secrets/`, `client/vless-*.txt`, `client/config*.json`, `qr/*`, `vpn-tun.json`
  содержат живые доступы; в git не попадают, в отчёты и скриншоты не вставлять.

Дата изменения: 2026-11-16
