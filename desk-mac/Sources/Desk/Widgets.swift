import AppKit
import DeskCore

/// The widget pages. A widget's data is read only while some phone is showing
/// it, and sent to a phone only when it changed. Slow readers (cswap, gh, the
/// session files) run off the main queue.
final class Widgets {
    private let hub: Hub
    /// Per phone: the widgets it shows, each with the line last sent.
    private var watching: [ObjectIdentifier: (Connection, [String: String])] = [:]
    private var timer: Timer?
    private let batteries = BatteryReader()

    private var ai: Msg?
    private var aiAt = Date.distantPast
    private var aiFetching = false

    private var git: Msg?
    private var pages: [String: String] = [:] // repository id → its address
    private var gitAt = Date.distantPast
    private var gitFetching = false

    private var sessions: [ClaudeSession]?
    private var sessionsAt = Date.distantPast
    private var sessionsFetching = false

    init(hub: Hub) { self.hub = hub }

    func on(_ c: Connection, _ m: Msg) {
        func fail(_ message: String) { c.send(["t": "error", "message": message]) }
        switch m["t"] as? String {
        case "widget_sub":
            guard let widget = m["widget"] as? String else { return }
            let key = ObjectIdentifier(c)
            var widgets = watching[key]?.1 ?? [:]
            if m["on"] as? Bool == true { widgets[widget] = "" } else { widgets[widget] = nil }
            watching[key] = widgets.isEmpty ? nil : (c, widgets)
            if widget == "claude", m["on"] as? Bool == true { sessionsAt = .distantPast } // newly opened: read them again
            tick()
        case "claude_switch":
            switchAccount(c, m["number"] as? Int ?? -1)
        case "claude_start":
            // The phone may only name a session Desk listed.
            guard let id = m["id"] as? String, let chat = sessions?.first(where: { $0.id == id }) else {
                return fail("That session isn't on the Mac's list any more.")
            }
            let resume = m["resume"] as? Bool == true
            // Open already: to its tab, not a second copy in a new one.
            if resume, let pid = Claude.running()[chat.id] {
                if let problem = Claude.focus(pid: pid) { fail(problem) }
                return
            }
            if let problem = Claude.start(folder: chat.folder, resume: resume ? chat.id : nil) { fail(problem) }
        case "claude_close":
            guard let id = m["id"] as? String, sessions?.contains(where: { $0.id == id }) == true else {
                return fail("That session isn't on the Mac's list any more.")
            }
            guard let pid = Claude.running()[id] else { return tick() } // already closed: the list catches up
            if let problem = Claude.close(pid: pid) { fail(problem) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.tick() }
        case "repo_open":
            guard let id = m["id"] as? String, let page = pages[id], let url = URL(string: page) else {
                return fail("That repository isn't on the Mac's list any more.")
            }
            if !NSWorkspace.shared.open(url) { fail("The Mac couldn't open the browser.") }
        default:
            break
        }
    }

    /// While a phone looks, a round every 2 s; asleep otherwise.
    private func tick() {
        watching = watching.filter { hub.isOpen($0.value.0) }
        let wanted = Set(watching.values.flatMap { $0.1.keys })
        if wanted.contains("ai") {
            if !aiFetching && Date().timeIntervalSince(aiAt) >= 60 { fetchAi() }
            if let ai { send("ai", ai) }
        }
        if wanted.contains("github") {
            // A failure is tried again after a minute; a good answer lasts ten.
            let lasts: TimeInterval = git?["available"] as? Bool == true ? 600 : 60
            if !gitFetching && Date().timeIntervalSince(gitAt) >= lasts { fetchGitHub() }
            if let git { send("github", git) }
        }
        if wanted.contains("claude") {
            if !sessionsFetching && Date().timeIntervalSince(sessionsAt) >= 30 { fetchSessions() }
            let open = Claude.running() // a few small files: read each round, so the phone sees one close at once
            if let sessions {
                send("claude", ["t": "claude", "sessions": sessions.map { s -> Msg in
                    open[s.id] == nil ? ["id": s.id, "name": s.name] : ["id": s.id, "name": s.name, "open": true]
                }])
            }
        }
        if wanted.contains("batteries") {
            send("batteries", batteries.message { [weak self] in self?.tick() })
        }
        timer?.invalidate()
        timer = wanted.isEmpty ? nil : Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.tick() }
    }

    private func fetchAi() {
        aiFetching = true
        aiAt = Date()
        Tool.run("cswap", ["list", "--json"]) { [weak self] output, _ in
            guard let self else { return }
            self.ai = AiLimits.message(fromCswap: output)
            self.aiFetching = false
            self.tick()
        }
    }

    private func fetchGitHub() {
        gitFetching = true
        gitAt = Date()
        Tool.run("gh", ["api", "graphql", "-f", "query=" + GitHub.query]) { [weak self] output, ok in
            guard let self else { return }
            let (message, urls) = GitHub.parse(ok ? output : nil)
            // A failed refresh keeps the last good answer on the page.
            if message["available"] as? Bool == true || self.git?["available"] as? Bool != true {
                (self.git, self.pages) = (message, urls)
            }
            self.gitFetching = false
            self.tick()
        }
    }

    /// While the page stays open the sessions keep their places; new ones come in at the front.
    private func fetchSessions() {
        sessionsFetching = true
        sessionsAt = Date()
        DispatchQueue.global().async {
            let now = Claude.sessions()
            DispatchQueue.main.async {
                let places = self.sessions.map { Dictionary(uniqueKeysWithValues: $0.enumerated().map { ($1.id, $0) }) }
                self.sessions = places.map { p in now.enumerated().sorted { (p[$0.1.id] ?? -1, $0.0) < (p[$1.1.id] ?? -1, $1.0) }.map(\.1) } ?? now
                self.sessionsFetching = false
                self.tick()
            }
        }
    }

    /// The phone may only name an account Desk listed.
    private func switchAccount(_ c: Connection, _ number: Int) {
        let accounts = ai?["accounts"] as? [Msg] ?? []
        guard let account = accounts.first(where: { $0["number"] as? Int == number }) else {
            return c.send(["t": "error", "message": "That account isn't on the Mac's list any more."])
        }
        if account["active"] as? Bool == true { return }
        Tool.run("cswap", ["switch", String(number), "--json"]) { [weak self] _, ok in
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

/// Command-line tools (cswap, gh, claude), wherever they're installed. Apps
/// opened from Finder don't get the shell's PATH, so their usual homes are
/// looked in too.
enum Tool {
    static let dirs = ["\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(NSHomeDirectory())/.cargo/bin"]

    static func path(_ name: String) -> String? {
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return (env + dirs).map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs off the main queue (it can take many seconds); `done` comes back on
    /// main with its output and whether it exited 0. Killed after 45 s.
    static func run(_ name: String, _ args: [String], done: @escaping (Data?, Bool) -> Void) {
        guard let path = path(name) else { return done(nil, false) }
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = (dirs + ["/usr/bin", "/bin"]).joined(separator: ":")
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
