import DeskCore
import Foundation

/// The widget pages. A widget's data is read only while some phone is showing
/// it, and sent to a phone only when it changed. AI limits come from cswap,
/// read once a minute (as the desktop widget does), off the main queue.
final class Widgets {
    private let hub: Hub
    /// Per phone: the widgets it shows, each with the line last sent.
    private var watching: [ObjectIdentifier: (Connection, [String: String])] = [:]
    private var ai: Msg?
    private var aiAt = Date.distantPast
    private var fetching = false
    private var timer: Timer?
    private let batteries = BatteryReader()

    init(hub: Hub) { self.hub = hub }

    func on(_ c: Connection, _ m: Msg) {
        switch m["t"] as? String {
        case "widget_sub":
            guard let widget = m["widget"] as? String else { return }
            let key = ObjectIdentifier(c)
            var widgets = watching[key]?.1 ?? [:]
            if m["on"] as? Bool == true { widgets[widget] = "" } else { widgets[widget] = nil }
            watching[key] = widgets.isEmpty ? nil : (c, widgets)
            tick()
        case "claude_switch":
            switchAccount(c, m["number"] as? Int ?? -1)
        default:
            break
        }
    }

    /// While a phone looks, a round every 2 s; asleep otherwise.
    private func tick() {
        watching = watching.filter { hub.isOpen($0.value.0) }
        let wanted = Set(watching.values.flatMap { $0.1.keys })
        if wanted.contains("ai") {
            if !fetching && Date().timeIntervalSince(aiAt) >= 60 { fetchAi() }
            if let ai { send("ai", ai) }
        }
        if wanted.contains("batteries") {
            send("batteries", batteries.message { [weak self] in self?.tick() })
        }
        timer?.invalidate()
        timer = wanted.isEmpty ? nil : Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.tick() }
    }

    private func fetchAi() {
        fetching = true
        aiAt = Date()
        Cswap.run(["list", "--json"]) { [weak self] output, _ in
            guard let self else { return }
            self.ai = AiLimits.message(fromCswap: output)
            self.fetching = false
            self.tick()
        }
    }

    /// The phone may only name an account Desk listed.
    private func switchAccount(_ c: Connection, _ number: Int) {
        let accounts = ai?["accounts"] as? [Msg] ?? []
        guard let account = accounts.first(where: { $0["number"] as? Int == number }) else {
            return c.send(["t": "error", "message": "That account isn't on the Mac's list any more."])
        }
        if account["active"] as? Bool == true { return }
        Cswap.run(["switch", String(number), "--json"]) { [weak self] _, ok in
            guard let self else { return }
            if !ok { return c.send(["t": "error", "message": "cswap couldn't switch accounts."]) }
            self.aiAt = .distantPast // read the accounts again now
            self.tick()
        }
    }

    private func send(_ widget: String, _ m: Msg) {
        guard let data = try? JSONSerialization.data(withJSONObject: m, options: [.sortedKeys]) else { return }
        let line = String(decoding: data, as: UTF8.self)
        for (key, (c, widgets)) in watching where widgets[widget] != nil && widgets[widget] != line {
            watching[key]?.1[widget] = line
            c.send(m)
        }
    }
}

/// cswap, wherever it's installed. Apps opened from Finder don't get the
/// shell's PATH, so its usual homes are looked in too.
enum Cswap {
    static var path: String? {
        let home = NSHomeDirectory()
        let dirs = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
            + ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.cargo/bin"]
        return dirs.map { "\($0)/cswap" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs off the main queue (it can take many seconds); `done` comes back on
    /// main with its output and whether it exited 0. Killed after 45 s.
    static func run(_ args: [String], done: @escaping (Data?, Bool) -> Void) {
        guard let path else { return done(nil, false) }
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            p.environment = env
            do { try p.run() } catch { return DispatchQueue.main.async { done(nil, false) } }
            let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: killer)
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            killer.cancel()
            let ok = p.terminationReason == .exit && p.terminationStatus == 0
            DispatchQueue.main.async { done(data, ok) }
        }
    }
}
