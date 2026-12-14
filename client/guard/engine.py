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
import resource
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
# Telegram ходит на IP, а не на домены: без ip_cidr он уходит в direct
# и зависает на 5-секундных таймаутах. Официальные CIDR Telegram.
TELEGRAM_IPS = [
    "91.108.4.0/22", "91.108.8.0/22", "91.108.12.0/22",
    "91.108.16.0/22", "91.108.20.0/22", "91.108.56.0/22",
    "91.105.192.0/23",
    "149.154.160.0/20", "185.76.151.0/24",
]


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
        "proxy_ips": list(TELEGRAM_IPS),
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
    # Один и тот же домен не должен быть одновременно в proxy и direct:
    # direct-правило стоит раньше и молча заворачивает proxy-сайт напрямую
    # (так speedtest.net уходил в direct и висел).
    proxy_set = set(normalize_domains(cfg.get("proxy_domains", [])))
    cfg["direct_domains"] = [
        d for d in cfg.get("direct_domains", [])
        if not normalize_domains([d]) or normalize_domains([d])[0] not in proxy_set
    ]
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
                         "routeOnly": bool(cfg.get("xray_route_only", True))},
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


def udp443_rule(cfg, proxy_only=None):
    """QUIC/UDP 443 через VLESS часто висит. reject даёт быстрый ICMP/RST,
    чтобы браузер сразу откатился на TCP; block (drop) заставляет ждать."""
    mode = cfg.get("udp443", "reject")
    rule = {"network": "udp", "port": 443}
    if proxy_only is not None:
        rule["domain_suffix"] = proxy_only
    if mode == "proxy":
        return None
    if mode == "block":
        rule["outbound"] = "block"
    else:
        rule["action"] = "reject"
        rule["method"] = "default"
        # Без no_drop после 50 reject за 30с sing-box переключается на drop,
        # и браузер снова начинает ждать QUIC-таймаут.
        rule["no_drop"] = True
    return rule


def build_singbox(cfg):
    # sing-box domain_suffix — без префикса domain: (это формат Xray/пресета)
    proxy = normalize_domains(cfg["proxy_domains"])
    direct = normalize_domains(cfg["direct_domains"])
    split = cfg.get("split_routing", True)
    mtu = int(cfg.get("tun_mtu", 1280))
    stack = cfg.get("tun_stack", "mixed")
    # FakeIP: для proxy-доменов отдаём приложению адрес из этого диапазона.
    # sing-box хранит соответствие IP->домен и отправляет на сервер уже домен,
    # поэтому не зависим от DNS-ответов и SNI для маршрутизации.
    fakeip_range = cfg.get("fakeip_range", "198.19.0.0/16")

    rules = [
        # 300ms по умолчанию мало: под нагрузкой TLS ClientHello приходит
        # позже, sniff не успевает — соединение уходит в direct и висит.
        {"action": "sniff", "timeout": cfg.get("sniff_timeout", "3s")},
        {"protocol": "dns", "action": "hijack-dns"},
    ]
    if cfg.get("bypass_lan", True):
        rules.append({"ip_is_private": True, "outbound": "direct"})

    if split:
        rules.append({"domain_suffix": direct, "outbound": "direct"})
        proxy_ips = cfg.get("proxy_ips") or []
        if proxy_ips:
            rules.append({"ip_cidr": proxy_ips, "outbound": "proxy"})
        q = udp443_rule(cfg, proxy)
        if q:
            rules.append(q)
        # QUIC на fake IP тоже не пускаем: иначе браузер ждёт UDP-таймаут.
        rules.append({"network": "udp", "port": 443,
                      "ip_cidr": [fakeip_range], "action": "reject",
                      "method": "default", "no_drop": True})
        rules.append({"domain_suffix": proxy, "outbound": "proxy"})
        # Страховка, если fakeip-маппинг не успел восстановить домен.
        rules.append({"ip_cidr": [fakeip_range], "outbound": "proxy"})
        direct_dns = default_gateway() or "8.8.8.8"
        dns = {
            "servers": [
                {"type": "fakeip", "tag": "fakeip",
                 "inet4_range": fakeip_range},
                {"type": "udp", "tag": "direct", "server": direct_dns},
            ],
            "rules": [
                {"domain_suffix": proxy, "server": "fakeip"},
                {"domain_suffix": direct, "server": "direct"},
            ],
            "final": "direct",
            "strategy": "ipv4_only",
            # macOS кэширует DNS сам; reverse_mapping помогает, когда
            # приложение приходит на уже полученный IP без повторного запроса.
            "reverse_mapping": True,
        }
        final = "direct"
        resolver = "direct"
    else:
        # Полный туннель: весь трафик в proxy, DNS тоже.
        # QUIC/UDP 443 через VLESS часто зависает — браузер откатится на TCP.
        q = udp443_rule(cfg)
        if q:
            rules.append(q)
        direct_dns = default_gateway() or "8.8.8.8"
        dns = {
            "servers": [
                {"type": "fakeip", "tag": "fakeip",
                 "inet4_range": fakeip_range},
                {"type": "udp", "tag": "direct", "server": direct_dns},
            ],
            "final": "fakeip",
            "strategy": "ipv4_only",
            "reverse_mapping": True,
        }
        final = "proxy"
        resolver = "direct"

    return {
        "log": {"level": cfg.get("log_level", "warn"), "timestamp": True},
        "dns": dns,
        "inbounds": [{
            "type": "tun", "tag": "tun-in",
            # 198.18.0.0/15 — benchmarking range; не пересекается с LAN-исключениями
            "address": ["198.18.0.1/30"],
            # Путь до 82.148.226.31 не держит 1452/1472. Внутренний пакет
            # 1400 + заголовки VLESS/Reality/TCP выходит за path MTU, поэтому
            # TUN MTU 1280: большой трафик (видео, превью, 5 МБ) не виснет.
            "mtu": mtu,
            "auto_route": True,
            "strict_route": False,
            "stack": stack,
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


def flush_dns():
    """Сбрасываем кэш, иначе после выключения IPv6 остаются AAAA-ответы."""
    if sys.platform != "darwin":
        return
    for cmd in (["dscacheutil", "-flushcache"],
                ["killall", "-HUP", "mDNSResponder"]):
        try:
            subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        except Exception:
            pass


def set_tun_dns(wd, server="198.18.0.1", svc=None):
    if sys.platform != "darwin":
        return
    svc = svc or active_service()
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


def set_ipv6_off(wd, svc=None):
    """TUN только IPv4; AAAA-адреса уходят мимо и дают зависания."""
    if sys.platform != "darwin":
        return
    svc = svc or active_service()
    if not svc:
        return
    try:
        out = subprocess.run(["networksetup", "-getinfo", svc],
                             capture_output=True, text=True, timeout=10).stdout
        mode = ""
        for line in out.splitlines():
            if line.startswith("IPv6:"):
                mode = line.split(":", 1)[1].strip()
        json.dump({"service": svc, "mode": mode},
                  open(os.path.join(wd, "ipv6.saved"), "w"))
        subprocess.run(["networksetup", "-setv6off", svc],
                       capture_output=True, text=True, timeout=10)
        flush_dns()
        print(f"  IPv6: {svc} off (было {mode or 'unknown'})")
    except Exception as e:
        print(f"  IPv6: ошибка ({e})")


def restore_ipv6(wd):
    if sys.platform != "darwin":
        return
    path = os.path.join(wd, "ipv6.saved")
    if not os.path.exists(path):
        return
    try:
        d = json.load(open(path))
        svc = d.get("service")
        mode = (d.get("mode") or "").lower()
    except Exception:
        return
    if not svc:
        return
    try:
        if mode.startswith("automatic"):
            subprocess.run(["networksetup", "-setv6automatic", svc],
                           capture_output=True, text=True, timeout=10)
        elif mode.startswith("link-local"):
            subprocess.run(["networksetup", "-setv6linklocal", svc],
                           capture_output=True, text=True, timeout=10)
        elif mode.startswith("off"):
            pass
        else:
            print(f"  IPv6: режим {mode!r} не восстанавливаю автоматически")
        flush_dns()
    except Exception:
        pass
    try:
        os.remove(path)
    except OSError:
        pass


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
        flush_dns()
    except Exception:
        pass
    try:
        os.remove(path)
    except OSError:
        pass


def add_excluded_routes(cfg, wd, gw=None):
    """На macOS route_exclude_address ломает auto_route — держим API через en0."""
    if sys.platform != "darwin":
        return []
    gw = gw or default_gateway()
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


def pid_alive(wd, name):
    path = os.path.join(wd, name + ".pid")
    if not os.path.exists(path):
        return False
    try:
        pid = int(open(path).read().strip())
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def pgrep_running(pattern):
    try:
        r = subprocess.run(["pgrep", "-f", pattern], capture_output=True,
                           text=True, timeout=5)
        return r.returncode == 0 and bool(r.stdout.strip())
    except Exception:
        return False


def tun_running(wd):
    if pid_alive(wd, "singbox") or pid_alive(wd, "xray"):
        return True
    # pid-файлы могли потеряться, а процессы остаться (был resource busy).
    return (pgrep_running(os.path.join(wd, "singbox.json"))
            or pgrep_running(os.path.join(wd, "xray.json")))


def cleanup_stale(wd):
    """Если прошлый запуск упал, в dns.saved/ipv6.saved остались значения,
    которые нельзя сохранять как «исходные»: иначе DNS навсегда станет TUN."""
    if tun_running(wd):
        return
    if os.path.exists(os.path.join(wd, "dns.saved")):
        print("  cleanup: восстанавливаю DNS от прошлого запуска")
        restore_dns(wd)
    if os.path.exists(os.path.join(wd, "ipv6.saved")):
        print("  cleanup: восстанавливаю IPv6 от прошлого запуска")
        restore_ipv6(wd)
    if os.path.exists(os.path.join(wd, "routes.added")):
        remove_excluded_routes(wd)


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


def raise_nofile():
    """GUI/launchd даёт soft 256 fd; Xray упирается в него на десятках
    CDN-соединений: первые работают, новые висят. Поднимаем до hard."""
    try:
        soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
        target = 1048576 if hard == resource.RLIM_INFINITY else min(int(hard), 1048576)
        if soft < target:
            resource.setrlimit(resource.RLIMIT_NOFILE, (target, hard))
            print(f"  nofile: {soft} -> {target}")
    except Exception as e:
        print(f"  nofile: не удалось поднять ({e})")


def start(args):
    raise_nofile()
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
    os.makedirs(wd, exist_ok=True)
    if args.mode == "tun" and tun_running(wd):
        print("TUN уже запущен. Сначала останови его: engine.py stop")
        return 1
    cleanup_stale(wd)
    # Запоминаем шлюз и сервис ДО запуска sing-box: после auto_route
    # default_gateway() может вернуть 198.18.0.1 (TUN), и DNS уйдёт в TUN.
    gw = default_gateway()
    svc = active_service()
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
    added = add_excluded_routes(cfg, wd, gw)
    if added:
        print(f"  excluded via {gw}: {len(added)} route(s)")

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
            # DNS уводим в TUN на публичный адрес: sing-box перехватывает
            # запросы (hijack-dns) и сам выбирает direct/remote resolver.
            # Если оставить DNS роутера, proxy-домены получают
            # отравленные/чужие IP и соединение висит до SNI.
            set_tun_dns(wd, "1.1.1.1", svc)
            set_ipv6_off(wd, svc)
            flush_dns()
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
        for proc in procs.values():
            try:
                proc.wait(timeout=3)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        # Не оставляем систему с DNS/IPv6 от неудавшегося запуска.
        restore_ipv6(wd)
        restore_dns(wd)
        remove_excluded_routes(wd)
        for name in procs:
            try:
                os.remove(os.path.join(wd, name + ".pid"))
            except OSError:
                pass
        return 1


def stop(args):
    wd = workdir(args)
    restore_ipv6(wd)
    restore_dns(wd)
    remove_excluded_routes(wd)
    names = ["singbox", "xray"]
    killed = []
    pids = {}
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
            pids[name] = pid
        except ProcessLookupError:
            pass
        except PermissionError:
            print(f"нет прав убить {name} pid {pid}; нужен root")
        try:
            os.remove(path)
        except OSError:
            pass
    # Если pid-файл потерялся, процессы всё равно нужно убить: иначе они
    # держат 1080/TUN и следующий запуск падает с resource busy.
    for pattern in (os.path.join(wd, "singbox.json"),
                    os.path.join(wd, "xray.json")):
        try:
            subprocess.run(["pkill", "-f", pattern], capture_output=True,
                           text=True, timeout=5)
        except Exception:
            pass
    # Даём sing-box убрать маршруты и закрыть TUN, иначе следующий старт
    # может увидеть старый utun/занятый порт.
    deadline = time.time() + 3
    while pids and time.time() < deadline:
        alive = False
        for name, pid in list(pids.items()):
            try:
                os.kill(pid, 0)
                alive = True
            except ProcessLookupError:
                pids.pop(name, None)
        if not alive:
            break
        time.sleep(0.2)
    for name, pid in pids.items():
        try:
            os.kill(pid, signal.SIGKILL)
        except Exception:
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
