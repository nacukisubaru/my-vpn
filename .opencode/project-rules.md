# my-vpn — правила и особенности проекта

Доступы — `.opencode/project-config.md`; значения — `secrets/*.json`.
Всегда учитывать этот файл при работе над проектом.

## What this is

Ops repo for one production VPN server: VLESS + Reality on 3x-ui/Xray (Debian/Ubuntu or RHEL-compatible with dnf), controlled from macOS. There is no application code, package manifest, build system, CI, or unit-test suite — only Bash and Python-stdlib scripts that SSH to the server and call the 3x-ui API.

The live 3x-ui panel is the source of truth. `client/vless-*.txt`, `client/config*.json`, `qr/*`, `secrets/vpn.json`, and `vpn-tun.json` are generated from it; do not treat them as source.

## Prerequisites

- Local scripts assume macOS (`networksetup`, `route`, `ifconfig`, BSD `nc -G`).
- Required: `python3`, `ssh`, `sshpass`, `docker`, `curl`, `openssl`, and `qrencode` (needed by `sync-client.sh`, but not checked by `make doctor`).
- `secrets/server.json`, `secrets/panel.json`, `secrets/vpn.json` must exist (created by `make install`); a fresh clone cannot run any of the operational scripts.
- `.tools/xray` and `.tools/sing-box` are downloaded on demand; `.tools/` is gitignored.

## Commands

- `make help` — all targets. `make doctor` — local dependencies, secrets, port reachability.
- Read-only checks: `make status`, `make links`, `./diag.sh` (layered TCP → TLS → tunnel diagnosis).
- `make test` (`./test-both.sh`) or `./test-tunnel.sh` — live integration checks: build `vpn-test-client`, push real traffic through the inbounds. Needs Docker and a reachable server; failures can be ISP/DPI blocking, so use `./diag.sh` to localize.
- `./sync-client.sh` — regenerate links, client configs, QR codes, and `secrets/vpn.json` from the panel after any inbound/client change. Deletes stale generated files; requires `qrencode`.
- `./rotate.sh [--sni D | --change-port | --port N | --without-sni | --no-keys]` — snapshot, mutate the live server, change keys (invalidates imported profiles), sync clients, verify. Exit 2 = changes applied but tunnel check failed. Don't use it just to test a code change.
- `./rollback.sh [snapshot]` — restore a snapshot; with no argument, list them.
- Local-only checks: `./mac-vpn.sh --test`, `./vpn-tun.sh --check` (no sudo, no server mutation).
- No test runner. The closest single check is `./verify-sni.sh <domain>`, which expects the `vpn-test-client` image to exist (the test scripts build it) and temporarily rewrites the live main inbound before restoring it.

## Wiring

- `provision/install.sh` runs `provision/steps/0*.sh` in order. Steps share state via `/tmp/prov-*.env|txt|json` and cannot run standalone; `make clean-prov` removes the temp files.
- `rssh.sh` — password SSH from `secrets/server.json` with retries. `xui-api.sh` — panel API over SSH because the panel listens only on `127.0.0.1`.
- Generated, do not hand-edit: `client/vless-*.txt`, `client/config*.json`, `qr/*`, `vpn-tun.json`, `secrets/vpn.json`. Durable inputs are `tools/build-client.py` (hardened config/routing), `data/rules-{proxy,direct}.txt`, `data/sni.txt`, `data/ports.txt`, and the `config-base.json` template built by `provision/steps/05-files.sh`.
- `data/rotation-state.json` is tracked script state (cooldowns, verified/`ok` flags), not configuration; rotation and verification modify it.
- `rotate.sh` rotates only inbound id 1 (main); the backup inbound (id 2) is not rotated.
- `change-dest.sh` is a deprecated wrapper that execs `rotate.sh --sni D --no-keys`.

## Conventions and gotchas

- `make install` is destructive: `01-base.sh` installs packages and resets the firewall (`ufw --force reset` on Debian; on firewalld it preserves existing rules and only adds ports); `PROV_ON_EXISTS=force` removes `/usr/local/x-ui`, `/etc/x-ui`, and the panel database. Use only on a clean dedicated server.
- Tunnel checks hardcode `82.148.226.31` (`test-tunnel.sh`, `test-both.sh`, `rotate.sh`, `verify-sni.sh`, `mac-vpn.sh`, `vpn-browser.sh`, `vpn-tun.sh`, `connect-link.sh`). If `secrets/server.json` holds a different host, these report failure on a healthy tunnel — compare against the host from secrets and update the constants. README and docs also describe the older `82.148.226.31` deployment and stale SNI values; prefer `secrets/vpn.json` and the panel as current.
- Keep comments, CLI output, docs, and commit messages in Russian — that is the repo convention.
- JSON is handled with inline `python3`; `jq` is not a project dependency.
- `secrets/`, `docs/snapshots/`, `backups/`, `client/vless-*.txt`, `client/config*.json`, `qr/`, `vpn-tun.json`, and `.tools/` are gitignored and contain live access material (snapshots include Reality private keys). Never print or commit their contents.
- Docs can lag scripts (e.g. `docs/ROLLBACK.md` still says the project is not a git repo). Trust the executable code.

## Deeper docs

`README.md` (overview, RU), `docs/ADMIN.md`, `docs/ROTATION.md`, `docs/ROLLBACK.md`, `docs/CLIENTS.md`, `docs/MAC-CONNECT.md`, `docs/CLIENT-SETUP.md`.
