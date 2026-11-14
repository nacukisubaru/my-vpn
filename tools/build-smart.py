#!/usr/bin/env python3
"""Собирает client/config-smart-82.json — Xray + системный прокси macOS.

Режимы:
  split_routing=true  — через VPN только proxy_domains, остальное напрямую;
  split_routing=false — весь трафик через VPN.

Использование:
    python3 tools/build-smart.py
    python3 tools/build-smart.py --config ~/Library/Application\\ Support/MyVPN/config.json
"""
import argparse
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_LINK = os.path.join(ROOT, "client", "vless-smart.txt")
OUT = os.path.join(ROOT, "client", "config-smart-82.json")
PROXY = os.path.join(ROOT, "data", "rules-proxy.txt")
DIRECT = os.path.join(ROOT, "data", "rules-direct.txt")


def read_list(path):
    out = []
    if not os.path.exists(path):
        return out
    for line in open(path, encoding="utf-8"):
        line = line.split("#", 1)[0].strip()
        if line:
            out.append(line)
    return out


def parse_link(url):
    if not url.startswith("vless://"):
        sys.exit("ссылка должна начинаться с vless://")
    body = url[len("vless://"):].split("#", 1)[0]
    main, _, query = body.partition("?")
    uuid, _, hostport = main.rpartition("@")
    host, port = hostport.partition("?")[0].rsplit(":", 1)
    params = {}
    for pair in query.split("&"):
        if pair:
            k, _, v = pair.partition("=")
            params[k.lower()] = v
    for need in ("pbk", "sid", "sni"):
        if not params.get(need):
            sys.exit(f"в ссылке нет {need}")
    return uuid, host, int(port), params


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", help="JSON настроек клиента")
    ap.add_argument("--link", help="файл vless:// ссылки")
    ap.add_argument("--out", default=OUT)
    args = ap.parse_args()

    cfg = {}
    if args.config:
        cfg = json.load(open(os.path.expanduser(args.config), encoding="utf-8"))

    link_path = cfg.get("link_file") or args.link or os.path.relpath(DEFAULT_LINK, ROOT)
    if not os.path.isabs(link_path):
        link_path = os.path.join(ROOT, link_path)
    if not os.path.exists(link_path):
        sys.exit(f"нет файла ссылки: {link_path}")

    uuid, host, port, p = parse_link(open(link_path, encoding="utf-8").read().strip())
    proxy = cfg.get("proxy_domains") or read_list(PROXY)
    direct = cfg.get("direct_domains") or read_list(DIRECT)
    split = cfg.get("split_routing", True)
    bypass_lan = cfg.get("bypass_lan", True)
    px = ["domain:" + d for d in proxy]
    dx = ["domain:" + d for d in direct]

    if split:
        rules = [
            {"type": "field",
             "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8",
                    "169.254.0.0/16", "::1/128", "fc00::/7", "fe80::/10"],
             "outboundTag": "direct"},
            {"type": "field", "protocol": ["bittorrent"], "outboundTag": "direct"},
            {"type": "field", "network": "udp", "port": 443,
             "domain": px, "outboundTag": "block"},
            {"type": "field", "domain": dx, "outboundTag": "direct"},
            {"type": "field", "port": 53, "outboundTag": "proxy"},
            {"type": "field", "domain": px, "outboundTag": "proxy"},
            {"type": "field", "network": "tcp,udp", "outboundTag": "direct"},
        ]
        dns = {
            "servers": [
                {"address": "https://1.1.1.1/dns-query", "domains": px},
                {"address": "1.1.1.1", "domains": px},
                "localhost",
            ],
            "queryStrategy": "UseIP",
        }
        final = "direct"
    else:
        rules = []
        if bypass_lan:
            rules.append({"type": "field",
                          "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
                                 "127.0.0.0/8", "169.254.0.0/16", "::1/128",
                                 "fc00::/7", "fe80::/10"],
                          "outboundTag": "direct"})
        rules.append({"type": "field", "network": "tcp,udp", "outboundTag": "proxy"})
        dns = {
            "servers": [{"address": "https://1.1.1.1/dns-query"}, "localhost"],
            "queryStrategy": "UseIP",
        }
        final = "proxy"

    out = {
        "log": {"loglevel": "warning"},
        "dns": dns,
        "inbounds": [
            {"tag": "socks-in", "listen": "127.0.0.1", "port": 1080, "protocol": "socks",
             "settings": {"auth": "noauth", "udp": True, "ip": "127.0.0.1"},
             "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"],
                          "routeOnly": True}},
            {"tag": "http-in", "listen": "127.0.0.1", "port": 1081, "protocol": "http",
             "settings": {"allowTransparent": False},
             "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"],
                          "routeOnly": True}},
        ],
        "outbounds": [
            {"tag": "proxy", "protocol": "vless",
             "settings": {"vnext": [{"address": host, "port": port,
                "users": [{"id": uuid, "encryption": "none",
                           "flow": p.get("flow", "xtls-rprx-vision")}]}]},
             "streamSettings": {
                 "network": "tcp", "security": "reality",
                 "realitySettings": {
                     "serverName": p["sni"],
                     "fingerprint": p.get("fp", "chrome"),
                     "publicKey": p["pbk"],
                     "shortId": p["sid"],
                     "spiderX": p.get("spx", "/").replace("%2F", "/"),
                 }}},
            {"tag": "direct", "protocol": "freedom", "settings": {}},
            {"tag": "block", "protocol": "blackhole", "settings": {}},
        ],
        "routing": {"domainStrategy": "IPIfNonMatch", "rules": rules, "final": final},
    }

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    json.dump(out, open(args.out, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    mode = "split" if split else "full"
    print(f"wrote {os.path.relpath(args.out, ROOT)}  "
          f"({mode}: proxy {len(proxy)}, direct {len(direct)})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
