# Импорт маршрутов в v2RayTun

Маршруты в v2RayTun — это отдельный объект `TrafficRules`, он не берётся из
`xrayConfig.routing` профиля. Поэтому для UI нужен импорт через буфер обмена.

## Основной вариант

1. Открой файл [`client/v2raytun-route-import.json`](../client/v2raytun-route-import.json).
2. Скопируй **всё содержимое** файла (это JSON с `proxyDomains` / `directDomains`).
3. В v2RayTun: **Settings → Routing → Import from clipboard**.
4. Должно появиться:
   - proxy-доменов: 18 (YouTube, Google, GitHub, AI);
   - direct-доменов: 57 (RU-сервисы, локальная сеть, geosite/geoip).

## Если приложение скажет «invalid format»

Попробуй полный preset:

1. Открой [`client/v2raytun-route-preset.json`](../client/v2raytun-route-preset.json).
2. Скопируй всё содержимое.
3. Снова **Settings → Routing → Import from clipboard**.

## Если в UI отдельные списки доменов

Скопируй в них построчно:

- proxy-список: [`client/v2raytun-proxy-domains.txt`](../client/v2raytun-proxy-domains.txt)
- direct-список: [`client/v2raytun-direct-domains.txt`](../client/v2raytun-direct-domains.txt)

## После импорта

- Проверь, что в Routing появились оба списка.
- `globalProxyServerEnabled: false` означает «через VPN только proxyDomains,
  остальное напрямую». Если YouTube не открывается, а direct-сайты работают —
  скажи, переключим на `true`/другой режим.
- Только после этого отключай DedProxy, подключай v2RayTun и проверяй:
  ```bash
  ping -c 3 google.com
  curl -s https://ifconfig.me/ip
  ```
  YouTube должен открыться; `ifconfig.me` — показать реальный IP, а не
  `149.33.59.23`, если split-маршрутизация применилась.

Файлы содержат только домены — ни UUID, ни ключей.
