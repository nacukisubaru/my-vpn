import AppKit
import Foundation

struct ClientConfig: Codable {
    var link_file: String
    var proxy_domains: [String]
    var direct_domains: [String]
    var bypass_lan: Bool
    var split_routing: Bool?
    var tun_mode: Bool?
    // Поля TUN/DNS. Раньше при сохранении из GUI они терялись и engine
    // возвращался к дефолтам. Теперь сохраняем их обратно.
    var tun_mtu: Int?
    var tun_stack: String?
    var udp443: String?
    var xray_route_only: Bool?
    var sniff_timeout: String?
    var proxy_ips: [String]?
    var exclude_hosts: [String]?
    var exclude_ips: [String]?
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var statusItem: NSStatusItem!
    var linkField: NSTextField!
    var proxyView: NSTextView!
    var directView: NSTextView!
    var proxyAddField: NSTextField!
    var directAddField: NSTextField!
    var tunCheck: NSButton!
    var splitCheck: NSButton!
    var bypassCheck: NSButton!
    var statusLabel: NSTextField!
    var connectButton: NSButton!
    var disconnectButton: NSButton!
    var repoRoot: URL!
    var proxyProcess: Process?
    var cfgTunMtu = 1280
    var cfgTunStack = "mixed"
    var cfgUdp443 = "reject"
    var cfgXrayRouteOnly = true
    var cfgSniffTimeout = "3s"
    var cfgProxyIps: [String]?
    var cfgExcludeHosts: [String]?
    var cfgExcludeIps: [String]?

    let workdir = "/tmp/myvpn"
    let configRelative = "client/guard/config.json"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        guard findRepoRoot() else {
            showAlert("Не найден проект", "Запусти приложение из папки my-vpn (рядом client/ и data/).")
            NSApp.terminate(nil)
            return
        }
        buildMenuBar()
        buildWindow()
        loadConfig()
        refreshStatus()
        Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Paths

    func findRepoRoot() -> Bool {
        var u = Bundle.main.bundleURL
        for _ in 0..<4 { u = u.deletingLastPathComponent() }
        let candidates = [u, URL(fileURLWithPath: FileManager.default.currentDirectoryPath)]
        for c in candidates {
            if FileManager.default.fileExists(atPath: c.appendingPathComponent("client/guard/engine.py").path) {
                repoRoot = c
                return true
            }
        }
        return false
    }

    var enginePath: String { repoRoot.appendingPathComponent("client/guard/engine.py").path }
    var xrayPath: String { repoRoot.appendingPathComponent(".tools/xray").path }
    var singboxPath: String { repoRoot.appendingPathComponent(".tools/sing-box").path }
    var configPath: String {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MyVPN")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json").path
    }

    // MARK: - UI

    func buildMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "VPN"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Показать окно", action: #selector(showWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Connect", action: #selector(connect), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Disconnect", action: #selector(disconnect), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q"))
        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
    }

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 660),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "MyVPN"
        window.center()
        window.isReleasedWhenClosed = false

        let content = NSView()
        window.contentView = content

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16),
        ])

        let linkRow = NSStackView()
        linkRow.orientation = .horizontal
        linkRow.spacing = 8
        linkRow.addArrangedSubview(NSTextField(labelWithString: "Ссылка:"))
        linkField = NSTextField(string: "client/vless-url.txt")
        linkField.widthAnchor.constraint(equalToConstant: 420).isActive = true
        linkRow.addArrangedSubview(linkField)
        let checkBtn = NSButton(title: "Проверить конфиг", target: self, action: #selector(checkConfig))
        linkRow.addArrangedSubview(checkBtn)
        stack.addArrangedSubview(linkRow)
        linkRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let cols = NSStackView()
        cols.orientation = .horizontal
        cols.spacing = 12
        cols.distribution = .fillEqually
        let (proxyCol, pv, pa) = makeColumn("Через VPN (proxy)", tag: 0)
        let (directCol, dv, da) = makeColumn("Напрямую (direct)", tag: 1)
        proxyView = pv
        directView = dv
        proxyAddField = pa
        directAddField = da
        cols.addArrangedSubview(proxyCol)
        cols.addArrangedSubview(directCol)
        stack.addArrangedSubview(cols)
        cols.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let bottom = NSStackView()
        bottom.orientation = .horizontal
        bottom.spacing = 10
        tunCheck = NSButton(checkboxWithTitle: "TUN (все приложения)", target: nil, action: nil)
        tunCheck.state = .on
        bottom.addArrangedSubview(tunCheck)
        splitCheck = NSButton(checkboxWithTitle: "Split", target: nil, action: nil)
        splitCheck.state = .on
        bottom.addArrangedSubview(splitCheck)
        bypassCheck = NSButton(checkboxWithTitle: "Bypass LAN", target: nil, action: nil)
        bypassCheck.state = .on
        bottom.addArrangedSubview(bypassCheck)
        let saveBtn = NSButton(title: "Сохранить", target: self, action: #selector(saveConfigAction))
        bottom.addArrangedSubview(saveBtn)
        connectButton = NSButton(title: "Connect", target: self, action: #selector(connect))
        connectButton.bezelColor = .systemGreen
        bottom.addArrangedSubview(connectButton)
        disconnectButton = NSButton(title: "Disconnect", target: self, action: #selector(disconnect))
        disconnectButton.bezelColor = .systemRed
        bottom.addArrangedSubview(disconnectButton)
        statusLabel = NSTextField(labelWithString: "Disconnected")
        statusLabel.textColor = .secondaryLabelColor
        bottom.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(bottom)

        let note = NSTextField(labelWithString:
            "TUN — все приложения (нужен пароль admin). Proxy — без admin, только приложения с системным прокси.")
        note.textColor = .secondaryLabelColor
        note.font = NSFont.systemFont(ofSize: 11)
        note.maximumNumberOfLines = 2
        stack.addArrangedSubview(note)

        window.makeKeyAndOrderFront(nil)
    }

    func makeColumn(_ title: String, tag: Int) -> (NSView, NSTextView, NSTextField) {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.boldSystemFont(ofSize: 12)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView()
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        scroll.heightAnchor.constraint(equalToConstant: 390).isActive = true
        scroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true

        let addField = NSTextField(string: "")
        addField.placeholderString = "новый домен"
        addField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let addBtn = NSButton(title: "+", target: self, action: #selector(addDomain))
        addBtn.tag = tag
        addBtn.bezelStyle = .rounded
        let delBtn = NSButton(title: "−", target: self, action: #selector(removeDomain))
        delBtn.tag = tag
        delBtn.bezelStyle = .rounded
        let addRow = NSStackView(views: [addField, addBtn, delBtn])
        addRow.orientation = .horizontal
        addRow.spacing = 4

        let hint = NSTextField(labelWithString: "Список можно править; − удаляет выделенную строку")
        hint.font = NSFont.systemFont(ofSize: 10)
        hint.textColor = .secondaryLabelColor

        let v = NSStackView(views: [label, scroll, addRow, hint])
        v.orientation = .vertical
        v.alignment = .leading
        v.spacing = 6
        return (v, tv, addField)
    }

    @objc func addDomain(_ sender: NSButton) {
        let field = sender.tag == 0 ? proxyAddField : directAddField
        let view = sender.tag == 0 ? proxyView : directView
        var d = field!.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if d.isEmpty { return }
        if d.hasPrefix("domain:") { d = String(d.dropFirst("domain:".count)) }
        if d.contains(" ") || d.hasPrefix("#") || d.hasPrefix("---") || d.hasPrefix("geosite:") || d.hasPrefix("geoip:") {
            showAlert("Некорректный домен", "Введи домен без пробелов, например instagram.com")
            return
        }
        var text = view!.string
        if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
        text += d + "\n"
        view!.string = text
        field!.stringValue = ""
    }

    @objc func removeDomain(_ sender: NSButton) {
        let view = sender.tag == 0 ? proxyView : directView
        let ns = view!.string as NSString
        var range = view!.selectedRange()
        if range.length == 0 {
            if ns.length == 0 { return }
            let loc = min(range.location, max(0, ns.length - 1))
            range = ns.lineRange(for: NSRange(location: loc, length: 0))
        }
        if range.length > 0 {
            view!.textStorage?.replaceCharacters(in: range, with: "")
        }
    }

    // MARK: - Config

    func sanitize(_ lines: [String]) -> [String] {
        return lines.compactMap { raw in
            var s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("#") || s.hasPrefix("---") { return nil }
            if s.hasPrefix("domain:") { s = String(s.dropFirst("domain:".count)) }
            if s.hasPrefix("geosite:") || s.hasPrefix("geoip:") || s.hasPrefix("regexp:") { return nil }
            if let hash = s.firstIndex(of: "#") {
                s = String(s[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            // комментарии-заголовки из rules-*.txt содержат пробелы
            if s.isEmpty || s.contains(" ") { return nil }
            return s
        }
    }

    func readLines(_ path: String) -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return sanitize(text.components(separatedBy: "\n"))
    }

    func loadConfig() {
        if let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
           let cfg = try? JSONDecoder().decode(ClientConfig.self, from: data) {
            linkField.stringValue = cfg.link_file
            proxyView.string = cfg.proxy_domains.joined(separator: "\n")
            directView.string = cfg.direct_domains.joined(separator: "\n")
            bypassCheck.state = cfg.bypass_lan ? .on : .off
            splitCheck.state = (cfg.split_routing ?? true) ? .on : .off
            tunCheck.state = (cfg.tun_mode ?? true) ? .on : .off
            cfgTunMtu = cfg.tun_mtu ?? 1280
            cfgTunStack = cfg.tun_stack ?? "mixed"
            cfgUdp443 = cfg.udp443 ?? "reject"
            cfgXrayRouteOnly = cfg.xray_route_only ?? true
            cfgSniffTimeout = cfg.sniff_timeout ?? "3s"
            cfgProxyIps = cfg.proxy_ips
            cfgExcludeHosts = cfg.exclude_hosts
            cfgExcludeIps = cfg.exclude_ips
            return
        }
        linkField.stringValue = "client/vless-smart.txt"
        proxyView.string = readLines(repoRoot.appendingPathComponent("data/rules-proxy.txt").path).joined(separator: "\n")
        directView.string = readLines(repoRoot.appendingPathComponent("data/rules-direct.txt").path).joined(separator: "\n")
        bypassCheck.state = .on
        splitCheck.state = .on
        tunCheck.state = .on
    }

    func saveConfig() -> Bool {
        let proxy = sanitize(proxyView.string.components(separatedBy: "\n"))
        let direct = sanitize(directView.string.components(separatedBy: "\n"))
        var link = linkField.stringValue.trimmingCharacters(in: .whitespaces)
        if link.isEmpty { link = "client/vless-url.txt" }
        let cfg = ClientConfig(link_file: link, proxy_domains: proxy, direct_domains: direct,
                               bypass_lan: bypassCheck.state == .on,
                               split_routing: splitCheck.state == .on,
                               tun_mode: tunCheck.state == .on,
                               tun_mtu: cfgTunMtu,
                               tun_stack: cfgTunStack,
                               udp443: cfgUdp443,
                               xray_route_only: cfgXrayRouteOnly,
                               sniff_timeout: cfgSniffTimeout,
                               proxy_ips: cfgProxyIps,
                               exclude_hosts: cfgExcludeHosts,
                               exclude_ips: cfgExcludeIps)
        do {
            let data = try JSONEncoder().encode(cfg)
            try data.write(to: URL(fileURLWithPath: configPath))
            return true
        } catch {
            showAlert("Ошибка сохранения", "\(error)")
            return false
        }
    }

    @objc func saveConfigAction() {
        if saveConfig() { statusLabel.stringValue = "Конфиг сохранён" }
    }

    // MARK: - Engine

    func runEngine(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = [enginePath] + args
        p.currentDirectoryURL = repoRoot
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    func shellQuote(_ s: String) -> String {
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func runAdmin(_ args: [String]) -> (Int32, String) {
        let cmd = "/usr/bin/python3 " + ([enginePath] + args).map(shellQuote).joined(separator: " ")
        let script = """
        #!/bin/bash
        cd \(shellQuote(repoRoot.path)) || exit 1
        \(cmd) 2>&1
        rc=$?
        echo
        echo "EXIT:$rc"
        exit 0
        """
        let scriptPath = "/tmp/myvpn-admin.sh"
        do {
            try script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptPath)
        } catch { return (1, "\(error)") }

        let osa = Process()
        osa.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        osa.arguments = ["-e", "do shell script \"/bin/bash \(scriptPath)\" with administrator privileges"]
        let pipe = Pipe()
        osa.standardOutput = pipe
        osa.standardError = pipe
        do { try osa.run() } catch { return (1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        osa.waitUntilExit()
        let out = String(data: data, encoding: .utf8) ?? ""
        if osa.terminationStatus != 0 { return (1, out) }
        if let r = out.range(of: "EXIT:") {
            let codeStr = out[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            let code = Int32(codeStr) ?? 1
            let body = String(out[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (code, body)
        }
        return (0, out)
    }

    var proxyScript: String { repoRoot.appendingPathComponent("vpn-smart.sh").path }
    var proxyLog: String { "/tmp/myvpn-proxy.log" }

    func runScript(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [proxyScript] + args
        p.currentDirectoryURL = repoRoot
        var env = ProcessInfo.processInfo.environment
        env["MYVPN_CONFIG"] = configPath
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    func stopProxy() {
        proxyProcess?.terminate()
        proxyProcess = nil
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [proxyScript, "--off"]
        p.currentDirectoryURL = repoRoot
        try? p.run()
        p.waitUntilExit()
    }

    var helperPath: String { "/usr/local/sbin/myvpn-helper" }

    func runHelper(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", helperPath] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    func helperWorks() -> Bool {
        guard FileManager.default.fileExists(atPath: helperPath) else { return false }
        return runHelper(["status"]).0 == 0
    }

    func stopTun() -> Bool {
        guard helperWorks() else {
            if isTunRunning() {
                DispatchQueue.main.async {
                    self.showAlert("TUN запущен без helper",
                                  "Один раз выполни:\nsudo \(self.repoRoot.path)/client/guard/install-helper.sh")
                }
                return false
            }
            return true
        }
        let (rc, out) = runHelper(["stop"])
        if rc != 0 {
            DispatchQueue.main.async {
                self.showAlert("Не удалось остановить TUN", out)
            }
            return false
        }
        return true
    }

    func startTunArgs() -> [String] {
        return ["start", "--mode", "tun", "--config", configPath, "--workdir", workdir,
                "--xray", xrayPath, "--sing-box", singboxPath]
    }

    func stopTunArgs() -> [String] { return ["stop", "--workdir", workdir] }

    func pgrep(_ pattern: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", pattern]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    func isTunRunning() -> Bool { pgrep("\(workdir)/singbox.json") }
    func isProxyRunning() -> Bool { pgrep("client/config-smart-82.json") }

    func startProxy() {
        // Нельзя держать TUN и proxy одновременно: браузер уйдёт в прокси,
        // а TUN перехватит остальное — получаются зависания.
        if !stopTun() { return }
        if proxyProcess?.isRunning == true {
            statusLabel.stringValue = "Уже подключено"
            return
        }
        statusLabel.stringValue = "Запускаю системный прокси…"
        statusLabel.textColor = .secondaryLabelColor
        var env = ProcessInfo.processInfo.environment
        env["MYVPN_CONFIG"] = configPath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [proxyScript]
        p.currentDirectoryURL = repoRoot
        p.environment = env
        FileManager.default.createFile(atPath: proxyLog, contents: nil)
        if let fh = FileHandle(forWritingAtPath: proxyLog) {
            p.standardOutput = fh
            p.standardError = fh
        }
        p.terminationHandler = { proc in
            DispatchQueue.main.async {
                if proc.terminationStatus != 0 {
                    self.statusLabel.stringValue = "Ошибка прокси"
                    self.statusLabel.textColor = .systemRed
                    self.statusItem.button?.title = "VPN"
                }
            }
        }
        do {
            try p.run()
            proxyProcess = p
            statusLabel.stringValue = "Connected (system proxy)"
            statusLabel.textColor = .systemGreen
            statusItem.button?.title = "VPN ●"
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.refreshStatus() }
        } catch {
            statusLabel.stringValue = "Ошибка запуска"
            statusLabel.textColor = .systemRed
            showAlert("Не удалось запустить прокси", "\(error)")
        }
    }

    @objc func connect() {
        guard saveConfig() else { return }
        if tunCheck.state == .on {
            // Если остался системный прокси от proxy-режима — выключаем,
            // иначе браузер пойдёт через прокси, а не через TUN.
            stopProxy()
            if !helperWorks() {
                statusLabel.stringValue = "TUN: helper не установлен"
                statusLabel.textColor = .systemRed
                showAlert("TUN без пароля не настроен",
                          "Один раз выполни в Terminal:\n\nsudo \(repoRoot.path)/client/guard/install-helper.sh\n\nПосле этого Connect работает без пароля.")
                return
            }
            // Перезапуск TUN, чтобы применить новые Split/списки/настройки.
            if !stopTun() { return }
            statusLabel.stringValue = "Запускаю TUN (без пароля)…"
            statusLabel.textColor = .secondaryLabelColor
            DispatchQueue.global().async {
                let (rc, out) = self.runHelper(["start", self.configPath])
                DispatchQueue.main.async {
                    if rc == 0 {
                        self.statusLabel.stringValue = "Connected (TUN)"
                        self.statusLabel.textColor = .systemGreen
                        self.statusItem.button?.title = "VPN ●"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refreshStatus() }
                    } else {
                        self.statusLabel.stringValue = "Ошибка TUN"
                        self.statusLabel.textColor = .systemRed
                        self.showAlert("Не удалось поднять TUN", out.isEmpty ? "Код \(rc)" : out)
                    }
                }
            }
        } else {
            startProxy()
        }
    }

    @objc func disconnect() {
        statusLabel.stringValue = "Останавливаю…"
        DispatchQueue.global().async {
            _ = self.stopTun()
            self.stopProxy()
            DispatchQueue.main.async {
                self.statusLabel.stringValue = "Disconnected"
                self.statusLabel.textColor = .secondaryLabelColor
                self.statusItem.button?.title = "VPN"
            }
        }
    }

    @objc func checkConfig() {
        guard saveConfig() else { return }
        statusLabel.stringValue = "Проверяю…"
        DispatchQueue.global().async {
            let result: (Int32, String)
            if self.tunCheck.state == .on {
                result = self.runEngine(["check", "--mode", "tun", "--config", self.configPath,
                                         "--workdir", self.workdir,
                                         "--xray", self.xrayPath, "--sing-box", self.singboxPath])
            } else {
                result = self.runScript(["--check"])
            }
            let (rc, out) = result
            DispatchQueue.main.async {
                self.statusLabel.stringValue = rc == 0 ? "Конфиг OK" : "Конфиг с ошибками"
                self.statusLabel.textColor = rc == 0 ? .systemGreen : .systemRed
                if !out.isEmpty { self.showAlert(rc == 0 ? "Конфиг OK" : "Ошибки конфига", out) }
            }
        }
    }

    func refreshStatus() {
        let tun = isTunRunning()
        let proxy = isProxyRunning()
        if tun && proxy {
            statusLabel.stringValue = "Конфликт: TUN + proxy"
            statusLabel.textColor = .systemRed
            statusItem.button?.title = "VPN ⚠"
        } else if tun {
            statusLabel.stringValue = "Connected (TUN)"
            statusLabel.textColor = .systemGreen
            statusItem.button?.title = "VPN ●"
        } else if proxy {
            statusLabel.stringValue = "Connected (system proxy)"
            statusLabel.textColor = .systemGreen
            statusItem.button?.title = "VPN ●"
        } else {
            statusLabel.stringValue = "Disconnected"
            statusLabel.textColor = .secondaryLabelColor
            statusItem.button?.title = "VPN"
        }
    }

    @objc func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func quitApp() {
        guard stopTun() else { return }
        stopProxy()
        NSApp.terminate(nil)
    }

    func showAlert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.alertStyle = .informational
        a.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
