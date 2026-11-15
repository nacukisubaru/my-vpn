import AppKit
import Foundation

struct ClientConfig: Codable {
    var link_file: String
    var proxy_domains: [String]
    var direct_domains: [String]
    var bypass_lan: Bool
    var split_routing: Bool?
    var tun_mode: Bool?
    var tun_mtu: Int?
    var tun_stack: String?
    var udp443: String?
    var xray_route_only: Bool?
    var sniff_timeout: String?
    var proxy_ips: [String]?
    var exclude_hosts: [String]?
    var exclude_ips: [String]?
}

struct VlessEntry: Codable {
    var id: String
    var name: String
    var link: String
    var added: Double
}

struct VlessStore: Codable {
    var selected: String?
    var items: [VlessEntry]
}

enum ConnState {
    case off
    case connecting
    case on
    case error
}

final class RoundPowerButton: NSButton {
    var powerState: ConnState = .off {
        didSet { applyState() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: 4)
        focusRingType = .none
        setButtonType(.momentaryChange)
        applyState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    func applyState() {
        let color: NSColor
        let text: String
        switch powerState {
        case .off:
            color = NSColor.systemGray.withAlphaComponent(0.45)
            text = "OFF"
        case .connecting:
            color = .systemYellow
            text = "···"
        case .on:
            color = .systemGreen
            text = "ON"
        case .error:
            color = .systemRed
            text = "!"
        }
        layer?.backgroundColor = color.cgColor
        let font = NSFont.systemFont(ofSize: 26, weight: .bold)
        let textColor: NSColor = (powerState == .connecting) ? .black : .white
        attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: textColor,
                .font: font,
            ])
    }
}

final class SidebarItemView: NSView {
    let icon = NSImageView()
    let label = NSTextField(labelWithString: "")
    var selected = false { didSet { update() } }
    var action: (() -> Void)?

    init(title: String, symbol: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 40).isActive = true

        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.imageScaling = .scaleProportionallyDown
        addSubview(icon)

        setAccessibilityRole(.button)
        setAccessibilityLabel(title)

        label.translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        addSubview(label)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        update()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        action?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    func update() {
        layer?.backgroundColor = selected
            ? NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
            : NSColor.clear.cgColor
        let color = selected ? NSColor.controlAccentColor : NSColor.secondaryLabelColor
        icon.contentTintColor = color
        label.textColor = color
        label.font = NSFont.systemFont(ofSize: 14, weight: selected ? .semibold : .medium)
    }
}

final class ConfigCellView: NSTableCellView {
    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    let subtitle = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = NSImage(systemSymbolName: "shield.lefthalf.filled", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        addSubview(icon)

        title.translatesAutoresizingMaskIntoConstraints = false
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.lineBreakMode = .byTruncatingTail
        addSubview(title)
        textField = title

        subtitle.translatesAutoresizingMaskIntoConstraints = false
        subtitle.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingTail
        addSubview(subtitle)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ entry: VlessEntry, selected: Bool) {
        title.stringValue = entry.name
        subtitle.stringValue = entry.subtitle
        icon.contentTintColor = selected ? .controlAccentColor : .secondaryLabelColor
    }
}

extension VlessEntry {
    var subtitle: String {
        let parsed = VlessEntry.parse(link)
        if let sni = parsed.sni, !sni.isEmpty {
            return "\(parsed.host):\(parsed.port) · SNI \(sni)"
        }
        return "\(parsed.host):\(parsed.port)"
    }

    static func parse(_ link: String) -> (host: String, port: String, sni: String?) {
        guard link.hasPrefix("vless://") else { return ("?", "?", nil) }
        let body = String(link.dropFirst("vless://".count)).split(separator: "#", maxSplits: 1).first.map(String.init) ?? ""
        let main = body.split(separator: "?", maxSplits: 1).first.map(String.init) ?? body
        let hostPort = main.split(separator: "@").last.map(String.init) ?? ""
        var host = "?"
        var port = "?"
        if hostPort.hasPrefix("[") {
            if let end = hostPort.firstIndex(of: "]") {
                host = String(hostPort[hostPort.index(after: hostPort.startIndex)..<end])
                let rest = hostPort[hostPort.index(after: end)...]
                if rest.hasPrefix(":") { port = String(rest.dropFirst()) }
            }
        } else {
            let parts = hostPort.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                host = String(parts[0])
                port = String(parts[1])
            }
        }
        var sni: String?
        if let q = body.split(separator: "?", maxSplits: 1).dropFirst().first {
            for pair in q.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2, kv[0] == "sni" {
                    sni = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                }
            }
        }
        return (host, port, sni)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    var window: NSWindow!
    var statusItem: NSStatusItem!
    var sidebar: NSVisualEffectView!
    var content: NSView!
    var mainPage: NSView!
    var settingsPage: NSView!
    var connectionSidebarItem: SidebarItemView!
    var settingsSidebarItem: SidebarItemView!

    var roundButton: RoundPowerButton!
    var statusLabel: NSTextField!
    var statusDetail: NSTextField!
    var configTable: NSTableView!
    var configScroll: NSScrollView!
    var deleteConfigButton: NSButton!

    var tunSwitch: NSSwitch!
    var splitSwitch: NSSwitch!
    var bypassSwitch: NSSwitch!
    var proxyView: NSTextView!
    var directView: NSTextView!
    var proxyAddField: NSTextField!
    var directAddField: NSTextField!
    var saveWorkItem: DispatchWorkItem?

    var repoRoot: URL!
    var proxyProcess: Process?
    var connState: ConnState = .off
    var desiredConnected = false

    var cfgTunMtu = 1280
    var cfgTunStack = "mixed"
    var cfgUdp443 = "reject"
    var cfgXrayRouteOnly = true
    var cfgSniffTimeout = "3s"
    var cfgProxyIps: [String]?
    var cfgExcludeHosts: [String]?
    var cfgExcludeIps: [String]?

    var vlessStore = VlessStore(selected: nil, items: [])

    let workdir = "/tmp/myvpn"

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
        loadVlessStore()
        refreshConfigTable()
        refreshStatus()
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Paths

    func findRepoRoot() -> Bool {
        var candidates: [URL] = []
        // 1. Путь, вшитый при сборке: работает и из /Applications.
        if let resource = Bundle.main.resourceURL?.appendingPathComponent("repo-path.txt"),
           let text = try? String(contentsOf: resource, encoding: .utf8) {
            let path = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty { candidates.append(URL(fileURLWithPath: path)) }
        }
        // 2. Путь при запуске из папки проекта (старый способ).
        var u = Bundle.main.bundleURL
        for _ in 0..<4 { u = u.deletingLastPathComponent() }
        candidates.append(u)
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        // 3. Типовые места, если приложение перенесли.
        candidates.append(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("projects/personal/my-vpn"))
        candidates.append(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("my-vpn"))
        for c in candidates {
            if FileManager.default.fileExists(atPath: c.appendingPathComponent("client/guard/engine.py").path) {
                repoRoot = c
                return true
            }
        }
        return false
    }

    var appSupportDir: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MyVPN")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var enginePath: String { repoRoot.appendingPathComponent("client/guard/engine.py").path }
    var xrayPath: String { repoRoot.appendingPathComponent(".tools/xray").path }
    var singboxPath: String { repoRoot.appendingPathComponent(".tools/sing-box").path }
    var configPath: String { appSupportDir.appendingPathComponent("config.json").path }
    var configsPath: String { appSupportDir.appendingPathComponent("configs.json").path }
    var selectedLinkPath: String { appSupportDir.appendingPathComponent("selected-vless.txt").path }

    // MARK: - Menu

    func buildMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "VPN"
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Показать окно", action: #selector(showWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Выход", action: #selector(quitApp), keyEquivalent: "q"))
        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
    }

    // MARK: - UI

    func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "MyVPN"
        window.minSize = NSSize(width: 940, height: 720)
        window.center()
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor

        let root = NSView()
        window.contentView = root

        sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .active
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sidebar)

        content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 210),
            content.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: root.topAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        buildSidebar()
        buildMainPage()
        buildSettingsPage()
        showConnectionPage()
        window.makeKeyAndOrderFront(nil)
    }

    func buildSidebar() {
        let title = NSTextField(labelWithString: "MyVPN")
        title.font = NSFont.systemFont(ofSize: 22, weight: .bold)
        title.textColor = .labelColor
        let subtitle = NSTextField(labelWithString: "VLESS · Reality")
        subtitle.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitle.textColor = .secondaryLabelColor

        connectionSidebarItem = SidebarItemView(title: "Подключение", symbol: "power")
        connectionSidebarItem.action = { [weak self] in self?.showConnectionPage() }
        settingsSidebarItem = SidebarItemView(title: "Настройки", symbol: "gearshape")
        settingsSidebarItem.action = { [weak self] in self?.showSettingsPage() }

        let version = NSTextField(labelWithString: "my-vpn")
        version.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        version.textColor = .tertiaryLabelColor

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(subtitle)
        stack.setCustomSpacing(22, after: subtitle)
        stack.addArrangedSubview(connectionSidebarItem)
        stack.addArrangedSubview(settingsSidebarItem)
        sidebar.addSubview(stack)
        sidebar.addSubview(version)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 22),
            connectionSidebarItem.widthAnchor.constraint(equalTo: stack.widthAnchor),
            settingsSidebarItem.widthAnchor.constraint(equalTo: stack.widthAnchor),
            version.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),
            version.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -14),
        ])
    }

    func showConnectionPage() {
        connectionSidebarItem.selected = true
        settingsSidebarItem.selected = false
        mainPage.isHidden = false
        settingsPage.isHidden = true
    }

    func showSettingsPage() {
        connectionSidebarItem.selected = false
        settingsSidebarItem.selected = true
        mainPage.isHidden = true
        settingsPage.isHidden = false
    }

    func buildMainPage() {
        mainPage = NSView()
        mainPage.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(mainPage)
        NSLayoutConstraint.activate([
            mainPage.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            mainPage.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            mainPage.topAnchor.constraint(equalTo: content.topAnchor),
            mainPage.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let title = NSTextField(labelWithString: "Подключение")
        title.font = NSFont.systemFont(ofSize: 26, weight: .bold)
        title.alignment = .center

        statusLabel = NSTextField(labelWithString: "Отключено")
        statusLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .center

        roundButton = RoundPowerButton(frame: .zero)
        roundButton.translatesAutoresizingMaskIntoConstraints = false
        roundButton.target = self
        roundButton.action = #selector(toggleConnection)
        roundButton.widthAnchor.constraint(equalToConstant: 138).isActive = true
        roundButton.heightAnchor.constraint(equalToConstant: 138).isActive = true
        roundButton.toolTip = "Включить / выключить VPN"
        roundButton.setAccessibilityLabel("Включить или выключить VPN")

        statusDetail = NSTextField(labelWithString: "Выбери конфигурацию и нажми кнопку")
        statusDetail.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusDetail.textColor = .tertiaryLabelColor
        statusDetail.alignment = .center

        let head = NSStackView()
        head.orientation = .vertical
        head.alignment = .centerX
        head.spacing = 6
        head.addArrangedSubview(title)
        head.addArrangedSubview(statusLabel)

        let center = NSStackView()
        center.orientation = .vertical
        center.alignment = .centerX
        center.spacing = 12
        center.addArrangedSubview(roundButton)
        center.addArrangedSubview(statusDetail)

        let configBox = makeConfigBox()

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 18
        stack.addArrangedSubview(head)
        stack.addArrangedSubview(center)
        stack.setCustomSpacing(22, after: center)
        stack.addArrangedSubview(configBox)

        mainPage.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: mainPage.centerXAnchor),
            stack.topAnchor.constraint(equalTo: mainPage.topAnchor, constant: 28),
            stack.widthAnchor.constraint(equalToConstant: 560),
            configBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    func makeConfigBox() -> NSView {
        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        box.layer?.cornerRadius = 12
        box.layer?.borderWidth = 1
        box.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor

        let title = NSTextField(labelWithString: "Конфигурации")
        title.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        let hint = NSTextField(labelWithString: "Выбранный конфиг используется при подключении")
        hint.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        hint.textColor = .secondaryLabelColor

        configTable = NSTableView()
        configTable.headerView = nil
        configTable.rowHeight = 52
        configTable.intercellSpacing = NSSize(width: 0, height: 4)
        configTable.backgroundColor = .clear
        configTable.selectionHighlightStyle = .regular
        configTable.allowsMultipleSelection = false
        configTable.focusRingType = .none
        configTable.dataSource = self
        configTable.delegate = self
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("config"))
        column.resizingMask = .autoresizingMask
        configTable.addTableColumn(column)
        configTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        configScroll = NSScrollView()
        configScroll.translatesAutoresizingMaskIntoConstraints = false
        configScroll.documentView = configTable
        configScroll.hasVerticalScroller = true
        configScroll.drawsBackground = false
        configScroll.borderType = .noBorder
        configScroll.heightAnchor.constraint(equalToConstant: 210).isActive = true

        let importButton = NSButton(title: "Импорт из буфера", target: self, action: #selector(importFromClipboard))
        importButton.bezelStyle = .rounded
        importButton.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        importButton.imagePosition = .imageLeading

        deleteConfigButton = NSButton(title: "Удалить", target: self, action: #selector(deleteSelectedConfig))
        deleteConfigButton.bezelStyle = .rounded
        deleteConfigButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        deleteConfigButton.imagePosition = .imageLeading
        deleteConfigButton.contentTintColor = .systemRed
        deleteConfigButton.isEnabled = false

        let buttons = NSStackView(views: [importButton, deleteConfigButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(hint)
        stack.addArrangedSubview(configScroll)
        stack.addArrangedSubview(buttons)

        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14),
            configScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        return box
    }

    func buildSettingsPage() {
        settingsPage = NSView()
        settingsPage.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(settingsPage)
        NSLayoutConstraint.activate([
            settingsPage.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            settingsPage.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            settingsPage.topAnchor.constraint(equalTo: content.topAnchor),
            settingsPage.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let title = NSTextField(labelWithString: "Настройки")
        title.font = NSFont.systemFont(ofSize: 26, weight: .bold)

        let settingsCard = NSView()
        settingsCard.wantsLayer = true
        settingsCard.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        settingsCard.layer?.cornerRadius = 12
        settingsCard.layer?.borderWidth = 1
        settingsCard.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor

        let tunSwitchRow = makeSwitchRow(
            title: "TUN (все приложения)",
            subtitle: "Перехватывает весь трафик. Требует установленный helper.",
            switchControl: &tunSwitch)
        let splitSwitchRow = makeSwitchRow(
            title: "Split routing",
            subtitle: "Через VPN только proxy-домены, остальное — напрямую.",
            switchControl: &splitSwitch)
        let bypassSwitchRow = makeSwitchRow(
            title: "Bypass LAN",
            subtitle: "Локальная сеть и роутер идут мимо VPN.",
            switchControl: &bypassSwitch)

        let switchStack = NSStackView(views: [tunSwitchRow, splitSwitchRow, bypassSwitchRow])
        switchStack.orientation = .vertical
        switchStack.alignment = .leading
        switchStack.spacing = 14
        switchStack.translatesAutoresizingMaskIntoConstraints = false
        settingsCard.addSubview(switchStack)
        NSLayoutConstraint.activate([
            switchStack.leadingAnchor.constraint(equalTo: settingsCard.leadingAnchor, constant: 16),
            switchStack.trailingAnchor.constraint(equalTo: settingsCard.trailingAnchor, constant: -16),
            switchStack.topAnchor.constraint(equalTo: settingsCard.topAnchor, constant: 14),
            switchStack.bottomAnchor.constraint(equalTo: settingsCard.bottomAnchor, constant: -14),
        ])

        let hint = NSTextField(labelWithString: "Изменения сохраняются сразу. Если VPN подключён — подключение перезапустится с новым конфигом.")
        hint.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        hint.textColor = .secondaryLabelColor
        hint.maximumNumberOfLines = 2

        let routesTitle = NSTextField(labelWithString: "Маршруты")
        routesTitle.font = NSFont.systemFont(ofSize: 16, weight: .semibold)

        let cols = NSStackView()
        cols.orientation = .horizontal
        cols.spacing = 12
        cols.distribution = .fillEqually
        let (proxyCol, pv, pa) = makeRouteColumn("Через VPN (proxy)", tag: 0)
        let (directCol, dv, da) = makeRouteColumn("Напрямую (direct)", tag: 1)
        proxyView = pv
        directView = dv
        proxyAddField = pa
        directAddField = da
        proxyView.delegate = self
        directView.delegate = self
        cols.addArrangedSubview(proxyCol)
        cols.addArrangedSubview(directCol)

        let stack = NSStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(settingsCard)
        stack.addArrangedSubview(hint)
        stack.setCustomSpacing(24, after: hint)
        stack.addArrangedSubview(routesTitle)
        stack.addArrangedSubview(cols)

        settingsPage.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: settingsPage.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: settingsPage.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: settingsPage.topAnchor, constant: 22),
            settingsCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            cols.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    func makeSwitchRow(title: String, subtitle: String, switchControl: inout NSSwitch!) -> NSView {
        let s = NSSwitch()
        s.target = self
        s.action = #selector(settingsChanged)
        switchControl = s

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let subtitleLabel = NSTextField(labelWithString: subtitle)
        subtitleLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.maximumNumberOfLines = 2

        let labels = NSStackView(views: [titleLabel, subtitleLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2

        let row = NSStackView(views: [s, labels])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    func makeRouteColumn(_ title: String, tag: Int) -> (NSView, NSTextView, NSTextField) {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
        scroll.heightAnchor.constraint(equalToConstant: 320).isActive = true

        let tv = NSTextView()
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 8, height: 8)
        tv.textContainer?.widthTracksTextView = true
        tv.backgroundColor = .clear
        scroll.documentView = tv

        let addField = NSTextField(string: "")
        addField.placeholderString = "новый домен"
        addField.font = NSFont.systemFont(ofSize: 11)
        addField.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let addBtn = NSButton(title: "+", target: self, action: #selector(addDomain))
        addBtn.tag = tag
        addBtn.bezelStyle = .rounded
        let delBtn = NSButton(title: "−", target: self, action: #selector(removeDomain))
        delBtn.tag = tag
        delBtn.bezelStyle = .rounded
        let addRow = NSStackView(views: [addField, addBtn, delBtn])
        addRow.orientation = .horizontal
        addRow.spacing = 4

        let v = NSStackView(views: [label, scroll, addRow])
        v.orientation = .vertical
        v.alignment = .leading
        v.spacing = 6
        scroll.widthAnchor.constraint(equalTo: v.widthAnchor).isActive = true
        return (v, tv, addField)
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
            proxyView.string = cfg.proxy_domains.joined(separator: "\n")
            directView.string = cfg.direct_domains.joined(separator: "\n")
            bypassSwitch.state = cfg.bypass_lan ? .on : .off
            splitSwitch.state = (cfg.split_routing ?? true) ? .on : .off
            tunSwitch.state = (cfg.tun_mode ?? false) ? .on : .off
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
        proxyView.string = readLines(repoRoot.appendingPathComponent("data/rules-proxy.txt").path).joined(separator: "\n")
        directView.string = readLines(repoRoot.appendingPathComponent("data/rules-direct.txt").path).joined(separator: "\n")
        bypassSwitch.state = .on
        splitSwitch.state = .on
        tunSwitch.state = .off
    }

    func saveConfig() -> Bool {
        let proxy = sanitize(proxyView.string.components(separatedBy: "\n"))
        let direct = sanitize(directView.string.components(separatedBy: "\n"))
        let link: String
        if let entry = selectedEntry {
            link = selectedLinkPath
            writeSelectedLink(entry)
        } else if FileManager.default.fileExists(atPath: selectedLinkPath) {
            link = selectedLinkPath
        } else {
            link = "client/vless-smart.txt"
        }
        let cfg = ClientConfig(link_file: link,
                               proxy_domains: proxy,
                               direct_domains: direct,
                               bypass_lan: bypassSwitch.state == .on,
                               split_routing: splitSwitch.state == .on,
                               tun_mode: tunSwitch.state == .on,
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

    func textDidChange(_ notification: Notification) {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            _ = self?.saveConfig()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    @objc func settingsChanged() {
        guard saveConfig() else { return }
        if connState == .on || connState == .connecting {
            restartConnection()
        } else {
            statusDetail.stringValue = "Настройки сохранены"
        }
    }

    // MARK: - VLESS configs

    func loadVlessStore() {
        if let data = try? Data(contentsOf: URL(fileURLWithPath: configsPath)),
           let store = try? JSONDecoder().decode(VlessStore.self, from: data) {
            vlessStore = store
        }
        if vlessStore.items.isEmpty {
            let defaultLink = repoRoot.appendingPathComponent("client/vless-smart.txt").path
            if let link = try? String(contentsOfFile: defaultLink, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               link.hasPrefix("vless://") {
                let entry = makeEntry(link)
                vlessStore.items = [entry]
                vlessStore.selected = entry.id
            }
        }
        if vlessStore.selected == nil || !vlessStore.items.contains(where: { $0.id == vlessStore.selected }) {
            vlessStore.selected = vlessStore.items.first?.id
        }
        saveVlessStore()
        if let entry = selectedEntry {
            writeSelectedLink(entry)
        }
    }

    var selectedEntry: VlessEntry? {
        guard let id = vlessStore.selected else { return nil }
        return vlessStore.items.first(where: { $0.id == id })
    }

    func makeEntry(_ link: String) -> VlessEntry {
        let parsed = VlessEntry.parse(link)
        var name = "\(parsed.host):\(parsed.port)"
        let base = name
        var n = 2
        while vlessStore.items.contains(where: { $0.name == name }) {
            name = "\(base) #\(n)"
            n += 1
        }
        return VlessEntry(id: UUID().uuidString, name: name, link: link, added: Date().timeIntervalSince1970)
    }

    func saveVlessStore() {
        do {
            let data = try JSONEncoder().encode(vlessStore)
            try data.write(to: URL(fileURLWithPath: configsPath))
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configsPath)
        } catch {
            showAlert("Ошибка сохранения конфигов", "\(error)")
        }
    }

    func writeSelectedLink(_ entry: VlessEntry) {
        do {
            try entry.link.write(toFile: selectedLinkPath, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: selectedLinkPath)
        } catch {
            showAlert("Ошибка записи конфига", "\(error)")
        }
    }

    func refreshConfigTable() {
        configTable.reloadData()
        if let id = vlessStore.selected,
           let row = vlessStore.items.firstIndex(where: { $0.id == id }) {
            configTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            configTable.scrollRowToVisible(row)
        }
        deleteConfigButton.isEnabled = configTable.selectedRow >= 0 && !vlessStore.items.isEmpty
    }

    func tableView(_ tableView: NSTableView, numberOfRowsInSection section: Int) -> Int {
        vlessStore.items.count
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        vlessStore.items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("config")
        var cell = tableView.makeView(withIdentifier: identifier, owner: self) as? ConfigCellView
        if cell == nil {
            cell = ConfigCellView(frame: .zero)
            cell?.identifier = identifier
        }
        let entry = vlessStore.items[row]
        cell?.configure(entry, selected: entry.id == vlessStore.selected)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = configTable.selectedRow
        guard row >= 0 && row < vlessStore.items.count else {
            deleteConfigButton.isEnabled = false
            return
        }
        let entry = vlessStore.items[row]
        vlessStore.selected = entry.id
        saveVlessStore()
        writeSelectedLink(entry)
        _ = saveConfig()
        deleteConfigButton.isEnabled = true
        if connState == .on {
            statusDetail.stringValue = "Конфиг выбран. Переподключись, чтобы применить."
        } else {
            statusDetail.stringValue = "Выбран \(entry.name)"
        }
    }

    @objc func importFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            showAlert("Буфер пуст", "Скопируй vless:// ссылку и повтори.")
            return
        }
        guard raw.hasPrefix("vless://") else {
            showAlert("Это не VLESS", "В буфере должна быть ссылка, начинающаяся с vless://")
            return
        }
        if let existing = vlessStore.items.first(where: { $0.link == raw }) {
            vlessStore.selected = existing.id
            saveVlessStore()
            writeSelectedLink(existing)
            _ = saveConfig()
            refreshConfigTable()
            statusDetail.stringValue = "Этот конфиг уже есть"
            return
        }
        let entry = makeEntry(raw)
        vlessStore.items.append(entry)
        vlessStore.selected = entry.id
        saveVlessStore()
        writeSelectedLink(entry)
        _ = saveConfig()
        refreshConfigTable()
        statusDetail.stringValue = "Добавлен \(entry.name)"
    }

    @objc func deleteSelectedConfig() {
        let row = configTable.selectedRow
        guard row >= 0 && row < vlessStore.items.count else { return }
        let entry = vlessStore.items[row]
        let alert = NSAlert()
        alert.messageText = "Удалить конфиг?"
        alert.informativeText = entry.name
        alert.addButton(withTitle: "Удалить")
        alert.addButton(withTitle: "Отмена")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if connState == .on || connState == .connecting {
            disconnect()
        }
        vlessStore.items.remove(at: row)
        if vlessStore.selected == entry.id {
            vlessStore.selected = vlessStore.items.first?.id
        }
        saveVlessStore()
        if let selected = selectedEntry {
            writeSelectedLink(selected)
        }
        _ = saveConfig()
        refreshConfigTable()
        statusDetail.stringValue = "Конфиг удалён"
    }

    // MARK: - Domains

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
        _ = saveConfig()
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
            _ = saveConfig()
        }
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

    func setConnState(_ state: ConnState) {
        connState = state
        roundButton.powerState = state
        switch state {
        case .off:
            statusItem.button?.title = "VPN"
        case .connecting:
            statusItem.button?.title = "VPN ···"
        case .on:
            statusItem.button?.title = "VPN ●"
        case .error:
            statusItem.button?.title = "VPN ⚠"
        }
    }

    func setStatus(_ text: String, color: NSColor) {
        statusLabel.stringValue = text
        statusLabel.textColor = color
    }

    @objc func toggleConnection() {
        switch connState {
        case .off, .error:
            connect()
        case .on:
            disconnect()
        case .connecting:
            break
        }
    }

    func connect() {
        guard selectedEntry != nil else {
            showAlert("Нет конфигурации", "Импортируй vless:// ссылку из буфера.")
            return
        }
        guard saveConfig() else { return }
        desiredConnected = true
        setConnState(.connecting)
        setStatus("Подключение…", color: .secondaryLabelColor)
        statusDetail.stringValue = tunSwitch.state == .on ? "Поднимаю TUN…" : "Запускаю системный прокси…"

        if tunSwitch.state == .on {
            stopProxy()
            if !helperWorks() {
                setConnState(.error)
                setStatus("TUN: helper не установлен", color: .systemRed)
                showAlert("TUN без пароля не настроен",
                          "Один раз выполни в Terminal:\n\nsudo \(repoRoot.path)/client/guard/install-helper.sh\n\nПосле этого кнопка работает без пароля.")
                return
            }
            if !stopTun() {
                setConnState(.error)
                setStatus("Не удалось остановить TUN", color: .systemRed)
                return
            }
            DispatchQueue.global().async {
                let (rc, out) = self.runHelper(["start", self.configPath])
                DispatchQueue.main.async {
                    if rc == 0 {
                        self.setConnState(.on)
                        self.setStatus("Подключено (TUN)", color: .systemGreen)
                        self.statusDetail.stringValue = "TUN · Split \(self.splitSwitch.state == .on ? "ON" : "OFF")"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refreshStatus() }
                    } else {
                        self.setConnState(.error)
                        self.setStatus("Ошибка TUN", color: .systemRed)
                        self.statusDetail.stringValue = "Проверь helper и лог"
                        self.showAlert("Не удалось поднять TUN", out.isEmpty ? "Код \(rc)" : out)
                    }
                }
            }
        } else {
            startProxy()
        }
    }

    func startProxy() {
        if !stopTun() {
            setConnState(.error)
            setStatus("Не удалось остановить TUN", color: .systemRed)
            return
        }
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
                guard self.desiredConnected else { return }
                if !self.isProxyRunning() {
                    self.setConnState(.error)
                    self.setStatus("Прокси остановился", color: .systemRed)
                    self.statusDetail.stringValue = "Проверь /tmp/myvpn-proxy.log"
                }
            }
        }
        do {
            try p.run()
            proxyProcess = p
            setConnState(.connecting)
            setStatus("Подключение…", color: .secondaryLabelColor)
            statusDetail.stringValue = "Запускаю Xray и системный прокси…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                guard self.desiredConnected, self.connState == .connecting else { return }
                if self.isProxyRunning() {
                    self.setConnState(.on)
                    self.setStatus("Подключено (proxy)", color: .systemGreen)
                    self.statusDetail.stringValue = "Системный прокси · Split \(self.splitSwitch.state == .on ? "ON" : "OFF")"
                } else {
                    self.setConnState(.error)
                    self.setStatus("Ошибка запуска прокси", color: .systemRed)
                    self.statusDetail.stringValue = "Проверь /tmp/myvpn-proxy.log"
                }
            }
        } catch {
            setConnState(.error)
            setStatus("Ошибка запуска", color: .systemRed)
            showAlert("Не удалось запустить прокси", "\(error)")
        }
    }

    @objc func disconnect() {
        desiredConnected = false
        setConnState(.connecting)
        setStatus("Отключение…", color: .secondaryLabelColor)
        statusDetail.stringValue = "Останавливаю…"
        DispatchQueue.global().async {
            let tunOK = self.stopTun()
            self.stopProxy()
            DispatchQueue.main.async {
                if tunOK {
                    self.setConnState(.off)
                    self.setStatus("Отключено", color: .secondaryLabelColor)
                    self.statusDetail.stringValue = "Выбери конфигурацию и нажми кнопку"
                } else {
                    self.setConnState(.error)
                    self.setStatus("Ошибка отключения", color: .systemRed)
                    self.statusDetail.stringValue = "Проверь helper"
                }
            }
        }
    }

    func restartConnection() {
        setConnState(.connecting)
        setStatus("Применяю настройки…", color: .secondaryLabelColor)
        statusDetail.stringValue = "Перезапускаю подключение…"
        DispatchQueue.global().async {
            _ = self.stopTun()
            self.stopProxy()
            DispatchQueue.main.async {
                self.connect()
            }
        }
    }

    func refreshStatus() {
        if connState == .connecting { return }
        let tun = isTunRunning()
        let proxy = isProxyRunning()
        if tun && proxy {
            setConnState(.error)
            setStatus("Конфликт: TUN + proxy", color: .systemRed)
            statusDetail.stringValue = "Отключи оба режима и подключись заново"
        } else if tun {
            setConnState(.on)
            setStatus("Подключено (TUN)", color: .systemGreen)
            statusDetail.stringValue = "TUN · Split \(splitSwitch.state == .on ? "ON" : "OFF")"
        } else if proxy {
            setConnState(.on)
            setStatus("Подключено (proxy)", color: .systemGreen)
            statusDetail.stringValue = "Системный прокси · Split \(splitSwitch.state == .on ? "ON" : "OFF")"
        } else if desiredConnected {
            setConnState(.error)
            setStatus("Соединение потеряно", color: .systemRed)
            statusDetail.stringValue = "Нажми кнопку, чтобы подключиться снова"
        } else {
            setConnState(.off)
            setStatus("Отключено", color: .secondaryLabelColor)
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
