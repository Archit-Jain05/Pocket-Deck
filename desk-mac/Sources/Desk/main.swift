import AppKit
import ApplicationServices
import DeskCore

/// The menu-bar icon, its menu, and the pairing code window.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PocketDeck", isDirectory: true)

    private let pairing = PairingStore(path: folder.appendingPathComponent("paired.json"))
    private lazy var hub = Hub(pairing: pairing, laptop: Host.current().localizedName ?? "Mac")
    private lazy var handler = Handler(hub: hub)
    private lazy var server = TcpServer(hub: hub)
    private lazy var usb = UsbmuxLink(hub: hub)
    private lazy var wifi = WifiServer(hub: hub)
    private lazy var bluetooth = BluetoothServer(hub: hub)
    private var item: NSStatusItem!
    private var codeWindow: CodeWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        hub.handler = handler
        hub.onNewPairing = { [weak self] _ in self?.codeWindow?.close() }
        handler.start()
        do { try server.start() } catch { NSLog("PocketDeck: can't listen on 47321: \(error)") }
        usb.start()
        do {
            try wifi.start()
            hub.wifi = { [weak self] in self?.wifi.info() }
        } catch {
            NSLog("PocketDeck: no Wi-Fi link: \(error)") // the cable still works
        }
        bluetooth.start()
        hub.bluetooth = { [weak self] in self?.bluetooth.info() }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "PocketDeck")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        // Keys, the trackpad and windows all need this; macOS asks once.
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    /// Opening PocketDeck again while it runs shows the pairing code: the
    /// menu-bar icon may be hidden behind the notch when the bar is full.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        pair()
        return false
    }

    /// Rebuilt each time it opens, so its status lines are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let n = hub.connected
        let ways = [("Wi-Fi", hub.connected(where: { $0.id.hasPrefix("wifi-") })), ("Bluetooth", hub.connected(where: { $0.id.hasPrefix("bt-") }))].filter { $0.1 > 0 }
        let over = ways.count == 1 && ways[0].1 == n ? " over \(ways[0].0)" : ways.isEmpty ? "" : " (" + ways.map { "\($0.1) over \($0.0)" }.joined(separator: ", ") + ")"
        menu.addItem(withTitle: (n == 0 ? "No device connected" : n == 1 ? "1 device connected" : "\(n) devices connected") + over, action: nil, keyEquivalent: "")
        if !AXIsProcessTrusted() {
            menu.addItem(withTitle: "Allow Accessibility…", action: #selector(openAccessibility), keyEquivalent: "").target = self
        }
        if let hint = handler.mediaHint {
            menu.addItem(withTitle: hint, action: nil, keyEquivalent: "")
        }
        if let due = iphoneDue() {
            menu.addItem(withTitle: due, action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Pair a device…", action: #selector(pair), keyEquivalent: "").target = self
        if !FrameCounter.allowed {
            menu.addItem(withTitle: "Turn on Game FPS…", action: #selector(turnOnFps), keyEquivalent: "").target = self
        }
        if let app = handler.games.lastFront {
            menu.addItem(withTitle: "\(app.name) is a game", action: #selector(markGame), keyEquivalent: "").target = self
            menu.addItem(withTitle: "\(app.name) isn't a game", action: #selector(markNotGame), keyEquivalent: "").target = self
        }
        if handler.spotifyLikes.connected {
            menu.addItem(withTitle: "Disconnect Spotify likes", action: #selector(disconnectSpotify), keyEquivalent: "").target = self
        } else {
            menu.addItem(withTitle: "Connect Spotify for likes…", action: #selector(connectSpotify), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PocketDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    /// Two days before the iPhone app stops opening (a free Apple account
    /// signs it for 7 days), a reminder; app/install-iphone.sh leaves the date.
    private func iphoneDue() -> String? {
        let file = Self.folder.appendingPathComponent("iphone-expires")
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let until = ISO8601DateFormatter().date(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        if until < Date() { return "The iPhone app has expired: run app/install-iphone.sh" }
        guard until.timeIntervalSinceNow < 2 * 86_400 else { return nil }
        let f = DateFormatter()
        f.dateFormat = "EEE h:mm a"
        return "The iPhone app stops opening \(f.string(from: until)): run app/install-iphone.sh"
    }

    @objc private func connectSpotify() { handler.spotifyLikes.connect() }
    @objc private func markGame() { handler.games.mark(isGame: true) }
    @objc private func markNotGame() { handler.games.mark(isGame: false) }

    /// The game stats page's FPS counts the game's frames on screen, which
    /// macOS allows only with Screen Recording. Asked once; after that, the
    /// setting is in System Settings.
    @objc private func turnOnFps() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Show game FPS on the phone"
        a.informativeText = "PocketDeck counts how often a game's window shows a new frame. macOS only lets it see the window with Screen Recording turned on. Nothing is recorded or kept: it counts frames, at a tiny size, while a game is on and the phone's Game stats page is open.\n\nAfter turning it on, quit PocketDeck and open it again."
        a.addButton(withTitle: "Continue")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }
    @objc private func disconnectSpotify() { handler.spotifyLikes.disconnect() }

    @objc private func pair() {
        codeWindow?.close()
        codeWindow = CodeWindow(code: pairing.open(), pairing: pairing)
        codeWindow?.show()
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

/// The 6-digit code, large, with the time it has left. Closing it cancels pairing.
final class CodeWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let pairing: PairingStore
    private let left = NSTextField(labelWithString: "")
    private var timer: Timer?

    init(code: String, pairing: PairingStore) {
        self.pairing = pairing
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Pair a device"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.delegate = self

        let spaced = code.map(String.init).joined(separator: " ")
        let digits = NSTextField(labelWithString: spaced)
        digits.font = .monospacedDigitSystemFont(ofSize: 48, weight: .semibold)
        let hint = NSTextField(labelWithString: "Type this code in PocketDeck on the phone.")
        hint.textColor = .secondaryLabelColor
        left.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [digits, hint, left])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        window.contentView = stack
        tick()
    }

    func show() {
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        let secs = Int(pairing.timeLeft.rounded(.up))
        if secs <= 0 { return close() }
        left.stringValue = "Works for \(secs / 60):\(String(format: "%02d", secs % 60)) more, for one device."
    }

    func close() {
        timer?.invalidate()
        window.close()
    }

    func windowWillClose(_ note: Notification) {
        timer?.invalidate()
        pairing.close()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
