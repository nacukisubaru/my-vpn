#!/usr/bin/env python3
"""Ядро клиента my-vpn: Xray (Reality) + sing-box TUN с маршрутизацией.

Архитектура:
  приложение -> TUN (sing-box) -> SOCKS 127.0.0.1:1080 (Xray) -> VLESS/Reality -> сервер

sing-box отвечает только за TUN и выбор доменов; Reality делает Xray, потому что
sing-box 1.14 не умеет Reality этого сервера.

Команды:
  engine.py check  --config ... [--mode tun|socks]
  engine.py start  --config ... [--mode tun|socks]
  engine.py stop   [--workdir ...]
  engine.py status [--workdir ...]
"""
import argparse
import json
import os
import signal
import socket
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_CONFIG = os.path.join(ROOT, "client", "guard", "config.json")
# Клиент работает со старым сервером 82.148.226.31; новый 149.33.59.23 не используем.
DEFAULT_LINK = os.path.join(ROOT, "client", "vless-smart.txt")
PROXY_LIST = os.path.join(ROOT, "data", "rules-proxy.txt")
DIRECT_LIST = os.path.join(ROOT, "data", "rules-direct.txt")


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
        raise SystemExit("ссылка должна начинаться с vless://")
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
            raise SystemExit(f"в ссылке нет {need}")
    return uuid, host, int(port), params


def default_config():
    return {
        "name": "my-vpn",
        "link_file": os.path.relpath(DEFAULT_LINK, ROOT),
        "proxy_domains": read_list(PROXY_LIST),
        "direct_domains": read_list(DIRECT_LIST),
        "exclude_ips": [],
        "exclude_hosts": ["api.deepseek.com", "platform.deepseek.com", "chat.deepseek.com"],
        "bypass_lan": True,
        "split_routing": True,
    }


def load_config(path):
    cfg = default_config()
    if path and os.path.exists(path):
        user = json.load(open(path, encoding="utf-8"))
        cfg.update(user)
    link_file = cfg.get("link_file") or os.path.relpath(DEFAULT_LINK, ROOT)
    if not os.path.isabs(link_file):
        link_file = os.path.join(ROOT, link_file)
    if not os.path.exists(link_file):
        raise SystemExit(f"нет файла ссылки: {link_file}")
    cfg["_link"] = open(link_file, encoding="utf-8").read().strip()
    return cfg


def build_xray(cfg, params, host, port, uuid):
    return {
        "log": {"loglevel": "warning"},
        "inbounds": [{
            "tag": "socks-in", "listen": "127.0.0.1", "port": 1080,
            "protocol": "socks",
            "settings": {"auth": "noauth", "udp": True, "ip": "127.0.0.1"},
            "sniffing": {"enabled": True, "destOverride": ["http", "tls", "quic"],
                         "routeOnly": True},
        }],
        "outbounds": [
            {"tag": "proxy", "protocol": "vless",
             "settings": {"vnext": [{"address": host, "port": port,
                "users": [{"id": uuid, "encryption": "none",
                           "flow": params.get("flow", "xtls-rprx-vision")}]}]},
             "streamSettings": {
                 "network": "tcp", "security": "reality",
                 "realitySettings": {
                     "serverName": params["sni"],
                     "fingerprint": params.get("fp", "chrome"),
                     "publicKey": params["pbk"],
                     "shortId": params["sid"],
                     "spiderX": params.get("spx", "/").replace("%2F", "/"),
                 }}},
            {"tag": "direct", "protocol": "freedom", "settings": {}},
            {"tag": "block", "protocol": "blackhole", "settings": {}},
        ],
        "routing": {"domainStrategy": "AsIs",
                    "rules": [{"type": "field", "network": "tcp,udp",
                               "outboundTag": "proxy"}]},
    }


def normalize_domains(items):
    out = []
    for raw in items:
        d = raw.strip()
        if not d or d.startswith("#"):
            continue
        if d.startswith("domain:"):
            d = d[len("domain:"):]
        elif d.startswith(("geosite:", "geoip:", "regexp:")):
            # простой движок не подключает geo/rule-set; такие строки пропускаем
            continue
        if d:
            out.append(d)
    return out


def build_singbox(cfg):
    # sing-box domain_suffix — без префикса domain: (это формат Xray/пресета)
    proxy = normalize_domains(cfg["proxy_domains"])
    direct = normalize_domains(cfg["direct_domains"])
    split = cfg.get("split_routing", True)

    rules = [
        {"action": "sniff"},
        {"protocol": "dns", "action": "hijack-dns"},
    ]
    if cfg.get("bypass_lan", True):
        rules.append({"ip_is_private": True, "outbound": "direct"})

    if split:
        rules += [
            {"domain_suffix": direct, "outbound": "direct"},
            {"network": "udp", "port": 443, "domain_suffix": proxy, "outbound": "block"},
            {"domain_suffix": proxy, "outbound": "proxy"},
        ]
        direct_dns = default_gateway() or "8.8.8.8"
        dns = {
            "servers": [
                {"type": "tcp", "tag": "remote", "server": "1.1.1.1",
                 "detour": "proxy"},
                {"type": "udp", "tag": "direct", "server": direct_dns},
            ],
            "rules": [
                {"domain_suffix": proxy, "server": "remote"},
                {"domain_suffix": direct, "server": "direct"},
            ],
            "final": "direct",
            "strategy": "ipv4_only",
        }
        final = "direct"
        resolver = "direct"
    else:
        # Полный туннель: весь трафик в proxy, DNS тоже.
        # QUIC/UDP 443 через VLESS часто зависает — браузер откатится на TCP.
        rules.append({"network": "udp", "port": 443, "outbound": "block"})
        dns = {
            "servers": [
                {"type": "tcp", "tag": "remote", "server": "1.1.1.1",
                 "detour": "proxy"},
                {"type": "tcp", "tag": "remote-backup", "server": "8.8.8.8",
                 "detour": "proxy"},
            ],
            "final": "remote",
            "strategy": "ipv4_only",
        }
        final = "proxy"
        resolver = "remote"

    return {
        "log": {"level": cfg.get("log_level", "warn"), "timestamp": True},
        "dns": dns,
        "inbounds": [{
            "type": "tun", "tag": "tun-in",
            # 198.18.0.0/15 — benchmarking range; не пересекается с LAN-исключениями
            "address": ["198.18.0.1/30"],
            "mtu": 1500,
            "auto_route": True,
            "strict_route": False,
            "stack": "mixed",
        }],
        "outbounds": [
            {"type": "socks", "tag": "proxy", "server": "127.0.0.1",
             "server_port": 1080, "version": "5"},
            {"type": "direct", "tag": "direct"},
            {"type": "block", "tag": "block"},
        ],
        "route": {
            "rules": rules,
            "final": final,
            "auto_detect_interface": True,
            "default_domain_resolver": resolver,
        },
    }


def workdir(args):
    if args.workdir:
        return args.workdir
    if sys.platform == "darwin":
        return os.path.expanduser("~/Library/Application Support/MyVPN")
    return "/tmp/myvpn"


def binary(args, name):
    if name == "xray":
        return args.xray or os.path.join(ROOT, ".tools", "xray")
    return args.singbox or os.path.join(ROOT, ".tools", "sing-box")


def write_configs(cfg, args, wd):
    os.makedirs(wd, exist_ok=True)
    uuid, host, port, params = parse_link(cfg["_link"])
    xray = build_xray(cfg, params, host, port, uuid)
    sing = build_singbox(cfg)
    xray_path = os.path.join(wd, "xray.json")
    sing_path = os.path.join(wd, "singbox.json")
    json.dump(xray, open(xray_path, "w"), ensure_ascii=False, indent=2)
    json.dump(sing, open(sing_path, "w"), ensure_ascii=False, indent=2)
    os.chmod(xray_path, 0o600)
    os.chmod(sing_path, 0o600)
    return xray_path, sing_path


def check(args):
    cfg = load_config(args.config)
    wd = workdir(args)
    xray_cfg, sing_cfg = write_configs(cfg, args, wd)
    xray = binary(args, "xray")
    sing = binary(args, "sing-box")
    ok = True
    if not os.path.exists(xray):
        print(f"нет Xray: {xray}"); ok = False
    else:
        r = subprocess.run([xray, "run", "-c", xray_cfg, "-test"],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print("Xray:", "OK" if r.returncode == 0 else "FAIL")
        if r.returncode != 0:
            print(r.stdout[-800:]); ok = False
    if args.mode == "tun":
        if not os.path.exists(sing):
            print(f"нет sing-box: {sing}"); ok = False
        else:
            r = subprocess.run([sing, "check", "-c", sing_cfg],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            print("sing-box:", "OK" if r.returncode == 0 else "FAIL")
            if r.returncode != 0:
                print(r.stdout[-800:]); ok = False
    print("config:", wd)
    return 0 if ok else 1


def other_vpn_connected():
    if sys.platform != "darwin":
        return ""
    try:
        out = subprocess.run(["scutil", "--nc", "list"], capture_output=True,
                             text=True, timeout=10).stdout
    except Exception:
        return ""
    lines = [l for l in out.splitlines() if "(Connected)" in l]
    return "\n".join(lines)


def default_interface():
    if sys.platform != "darwin":
        return ""
    try:
        out = subprocess.run(["route", "-n", "get", "default"], capture_output=True,
                             text=True, timeout=5).stdout
    except Exception:
        return ""
    for line in out.splitlines():
        if "interface:" in line:
            return line.split(":", 1)[1].strip()
    return ""


def default_gateway():
    if sys.platform != "darwin":
        return None
    try:
        out = subprocess.run(["route", "-n", "get", "default"], capture_output=True,
                             text=True, timeout=5).stdout
    except Exception:
        return None
    for line in out.splitlines():
        if "gateway:" in line:
            return line.split(":", 1)[1].strip()
    return None


def active_service():
    if sys.platform != "darwin":
        return None
    try:
        route = subprocess.run(["route", "-n", "get", "default"], capture_output=True,
                               text=True, timeout=5).stdout
        iface = ""
        for line in route.splitlines():
            if "interface:" in line:
                iface = line.split(":", 1)[1].strip()
        out = subprocess.run(["networksetup", "-listnetworkserviceorder"],
                             capture_output=True, text=True, timeout=10).stdout
        prev = ""
        for line in out.splitlines():
            if line.startswith("(") and ")" in line:
                prev = line.split(")", 1)[1].strip()
            if iface and f"Device: {iface})" in line and prev:
                return prev
    except Exception:
        pass
    for cand in ("Wi-Fi", "Ethernet"):
        r = subprocess.run(["networksetup", "-listallnetworkservices"],
                           capture_output=True, text=True, timeout=10)
        if cand in r.stdout.splitlines():
            return cand
    return None


def set_tun_dns(wd, server="198.18.0.1"):
    if sys.platform != "darwin":
        return
    svc = active_service()
    if not svc:
        print("  DNS: не удалось определить сетевой сервис")
        return
    try:
        out = subprocess.run(["networksetup", "-getdnsservers", svc],
                             capture_output=True, text=True, timeout=10).stdout
        servers = [l.strip() for l in out.splitlines()
                   if l.strip() and "aren't any" not in l]
        json.dump({"service": svc, "servers": servers},
                  open(os.path.join(wd, "dns.saved"), "w"))
        subprocess.run(["networksetup", "-setdnsservers", svc, server],
                       capture_output=True, text=True, timeout=10)
        print(f"  DNS: {svc} -> {server}")
    except Exception as e:
        print(f"  DNS: ошибка ({e})")


def restore_dns(wd):
    if sys.platform != "darwin":
        return
    path = os.path.join(wd, "dns.saved")
    if not os.path.exists(path):
        return
    try:
        d = json.load(open(path))
    except Exception:
        return
    svc = d.get("service")
    if not svc:
        return
    servers = d.get("servers") or []
    try:
        if servers:
            subprocess.run(["networksetup", "-setdnsservers", svc] + servers,
                           capture_output=True, text=True, timeout=10)
        else:
            subprocess.run(["networksetup", "-setdnsservers", svc, "empty"],
                           capture_output=True, text=True, timeout=10)
    except Exception:
        pass
    try:
        os.remove(path)
    except OSError:
        pass


def add_excluded_routes(cfg, wd):
    """На macOS route_exclude_address ломает auto_route — держим API через en0."""
    if sys.platform != "darwin":
        return []
    gw = default_gateway()
    if not gw:
        return []
    added = []
    for cidr in cfg.get("exclude_ips", []):
        if cidr.endswith("/32"):
            cmd = ["route", "add", "-host", cidr[:-3], gw]
        else:
            cmd = ["route", "add", "-net", cidr, gw]
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            if r.returncode == 0:
                added.append(cidr)
        except Exception:
            pass
    if added:
        path = os.path.join(wd, "routes.added")
        open(path, "w").write("\n".join(added) + "\n")
        os.chmod(path, 0o600)
    return added


def remove_excluded_routes(wd):
    path = os.path.join(wd, "routes.added")
    if not os.path.exists(path):
        return
    for cidr in open(path).read().split():
        if cidr.endswith("/32"):
            cmd = ["route", "delete", "-host", cidr[:-3]]
        else:
            cmd = ["route", "delete", "-net", cidr]
        try:
            subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        except Exception:
            pass
    try:
        os.remove(path)
    except OSError:
        pass


def wait_port(port, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        s = socket.socket()
        s.settimeout(0.5)
        try:
            s.connect(("127.0.0.1", port))
            s.close()
            return True
        except OSError:
            s.close()
            time.sleep(0.25)
    return False


def start(args):
    if args.mode == "tun" and os.geteuid() != 0:
        print("TUN требует root. Запусти через helper с правами администратора.")
        return 1
    if args.mode == "tun":
        vpn = other_vpn_connected()
        if vpn and not args.force:
            print("Уже подключён другой VPN — сначала отключи его:")
            print(vpn)
            print("(или запусти с --force, если уверен)")
            return 1
        iface = default_interface()
        if iface.startswith("utun") and not args.force:
            print(f"default route уже через {iface}; похоже, другой VPN активен.")
            print("Отключи его или запусти с --force.")
            return 1

    cfg = load_config(args.config)
    wd = workdir(args)
    xray_cfg, sing_cfg = write_configs(cfg, args, wd)
    xray = binary(args, "xray")
    sing = binary(args, "sing-box")

    # Критично: соединение Xray к самому VPN-серверу не должно попадать в TUN,
    # иначе получается петля proxy -> Xray -> server -> TUN -> proxy.
    excludes = list(cfg.get("exclude_ips", []))
    try:
        _, host, _, _ = parse_link(cfg["_link"])
        ip = socket.gethostbyname(host)
        if ip + "/32" not in excludes:
            excludes.append(ip + "/32")
    except Exception:
        pass
    for host in cfg.get("exclude_hosts", []):
        try:
            ip = socket.gethostbyname(host)
            if ip + "/32" not in excludes:
                excludes.append(ip + "/32")
        except Exception:
            pass
    cfg["exclude_ips"] = excludes
    added = add_excluded_routes(cfg, wd)
    if added:
        print(f"  excluded via {default_gateway()}: {len(added)} route(s)")

    log = open(os.path.join(wd, "engine.log"), "ab")
    procs = {}
    try:
        p = subprocess.Popen([xray, "run", "-c", xray_cfg], stdout=log,
                             stderr=subprocess.STDOUT, start_new_session=True)
        procs["xray"] = p
        if not wait_port(1080):
            raise RuntimeError("Xray не поднял SOCKS 1080")
        if args.mode == "tun":
            p2 = subprocess.Popen([sing, "run", "-c", sing_cfg], stdout=log,
                                  stderr=subprocess.STDOUT, start_new_session=True)
            procs["singbox"] = p2
            time.sleep(2)
            if p2.poll() is not None:
                raise RuntimeError("sing-box завершился; смотри engine.log")
            # В full-режиме DNS идёт на роутер напрямую (TUN-capture DNS на macOS
            # даёт пустые ответы). В split — DNS через TUN для proxy-доменов.
            if cfg.get("split_routing", True):
                set_tun_dns(wd, "198.18.0.1")
            else:
                set_tun_dns(wd, default_gateway() or "192.168.0.1")
        for name, proc in procs.items():
            open(os.path.join(wd, name + ".pid"), "w").write(str(proc.pid))
        print(f"started mode={args.mode} workdir={wd}")
        for name, proc in procs.items():
            print(f"  {name}: pid {proc.pid}")
        return 0
    except Exception as e:
        print("ERROR:", e)
        for proc in procs.values():
            proc.terminate()
        return 1


def stop(args):
    wd = workdir(args)
    restore_dns(wd)
    remove_excluded_routes(wd)
    names = ["singbox", "xray"]
    killed = []
    for name in names:
        path = os.path.join(wd, name + ".pid")
        if not os.path.exists(path):
            continue
        try:
            pid = int(open(path).read().strip())
        except Exception:
            continue
        try:
            os.kill(pid, signal.SIGTERM)
            killed.append((name, pid))
        except ProcessLookupError:
            pass
        except PermissionError:
            print(f"нет прав убить {name} pid {pid}; нужен root")
        try:
            os.remove(path)
        except OSError:
            pass
    print("stopped:", ", ".join(f"{n}:{p}" for n, p in killed) or "nothing")
    return 0


def status(args):
    wd = workdir(args)
    for name in ("xray", "singbox"):
        path = os.path.join(wd, name + ".pid")
        if not os.path.exists(path):
            print(f"{name}: not running")
            continue
        try:
            pid = int(open(path).read().strip())
            os.kill(pid, 0)
            print(f"{name}: running pid {pid}")
        except Exception:
            print(f"{name}: pid file but not running")
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("check", "start"):
        p = sub.add_parser(name)
        p.add_argument("--config", default=os.environ.get("MYVPN_CONFIG", DEFAULT_CONFIG))
        p.add_argument("--mode", choices=["tun", "socks"], default="tun")
        p.add_argument("--workdir")
        p.add_argument("--xray")
        p.add_argument("--sing-box", dest="singbox")
        p.add_argument("--force", action="store_true")
    for name in ("stop", "status"):
        p = sub.add_parser(name)
        p.add_argument("--workdir")
    args = ap.parse_args()
    return {"check": check, "start": start, "stop": stop, "status": status}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
