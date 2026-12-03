import AppKit
import DeskCore

/// Claude Code on this Mac: its saved sessions, and opening one in Warp
/// (else Terminal).
enum Claude {
    static let tail = 256 * 1024 // Claude Code keeps writing the title near the end
    static let headLines = 2000  // a carried-on session starts with much besides its folder

    /// The sessions under ~/.claude/projects, most recently used first. Only
    /// each one's working folder and title are read from it. Slow: off main.
    static func sessions() -> [ClaudeSession] {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        let files = dirs.flatMap { dir in
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == "jsonl" }
        }.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }

        let temps = [NSTemporaryDirectory(), "/private/var/folders/", "/var/folders/", "/tmp/", "/private/tmp/"]
        let when = DateFormatter()
        when.dateFormat = "d MMM, HH:mm"
        var found: [(session: ClaudeSession, continuedIn: String?)] = []
        for (file, modified) in files {
            let id = file.deletingPathExtension().lastPathComponent
            guard ClaudeSessions.isSessionId(id),
                  let cwd = ClaudeSessions.folder(in: cwdLines(file), project: file.deletingLastPathComponent().lastPathComponent),
                  !temps.contains(where: { cwd.hasPrefix($0) }), fm.fileExists(atPath: cwd) else { continue }
            let end = endLines(file)
            let name = ClaudeSessions.name(in: end) ?? "Untitled · " + when.string(from: modified)
            found.append((ClaudeSession(id: id, name: name, folder: cwd), ClaudeSessions.continuedIn(end)))
            if found.count >= ClaudeSessions.max { break }
        }
        return ClaudeSessions.current(found)
    }

    /// The lines naming a folder among the first 2000 (only those are kept:
    /// chat lines can be megabytes).
    static func cwdLines(_ file: URL) -> [String] {
        guard let h = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? h.close() }
        let needle = Data("\"cwd\"".utf8)
        var kept: [String] = [], seen = 0, rest = Data()
        while seen < headLines, let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty {
            rest.append(chunk)
            var lines = rest.split(separator: 0x0A, omittingEmptySubsequences: false)
            rest = Data(lines.removeLast())
            for line in lines.prefix(headLines - seen) where line.range(of: needle) != nil {
                kept.append(String(decoding: line, as: UTF8.self))
            }
            seen += lines.count
            if rest.count > 64 << 20 { break } // one line this long names no folder
        }
        if seen < headLines, rest.range(of: needle) != nil { kept.append(String(decoding: rest, as: UTF8.self)) }
        return kept
    }

    static func endLines(_ file: URL) -> [String] {
        guard let h = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        let data = (try? h.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
    }

    static var path: String? {
        Tool.path("claude") ?? ["\(NSHomeDirectory())/.claude/local/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static let warp = "dev.warp.Warp-Stable"
    static let tabConfig = "pocketdeck_claude"

    /// Opens a terminal tab in `folder` running Claude Code, reopening the
    /// session `resume` if given; the shell stays when Claude exits. Nil on
    /// success, else what's wrong.
    static func start(folder: String, resume: String?) -> String? {
        guard let claude = path else { return "Claude Code isn't installed on the Mac." }
        if let resume, !ClaudeSessions.isSessionId(resume) { return "That isn't a Claude Code session." }
        guard FileManager.default.fileExists(atPath: folder) else { return "That folder isn't there any more." }
        let command = quote(claude) + (resume.map { " --resume \($0)" } ?? "")

        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: warp) != nil {
            // A Warp tab config, opened by its URI: a new tab, in the folder, running the command.
            guard !folder.contains("{{") else { return "Warp can't open that folder's name." }
            let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".warp/tab_configs")
            let file = dir.appendingPathComponent(tabConfig + ".toml")
            let config = """
                # Written by PocketDeck to open Claude Code from the phone; removed after use.
                name = "Claude Code (PocketDeck)"

                [[panes]]
                id = "main"
                type = "terminal"
                directory = "\(toml(folder))"
                commands = ["\(toml(command))"]

                """
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try config.write(to: file, atomically: true, encoding: .utf8)
            } catch { return "Couldn't set up the Warp tab." }
            guard NSWorkspace.shared.open(URL(string: "warp://tab_config/\(tabConfig)")!) else { return "Couldn't open Warp." }
            bringWarpForward(after: 0.8) // the new tab takes a moment
            // Not left in Warp's + menu, pointing at whichever session was last.
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { try? FileManager.default.removeItem(at: file) }
            return nil
        }

        // Terminal runs a .command file; it deletes itself and leaves a shell open.
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pocketdeck-\(UUID().uuidString).command")
        let script = "#!/bin/zsh -l\nrm -f \"$0\"\ncd \(quote(folder)) && \(command)\nexec zsh -l\n"
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch { return "Couldn't set up the terminal." }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return "Terminal isn't on the Mac." }
        NSWorkspace.shared.open([file], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        return nil
    }

    // MARK: Sessions open now

    /// Session id → the Claude process it's open in, for those in a terminal.
    static func running() -> [String: Int32] {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/sessions")
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.compactMap { try? Data(contentsOf: $0) }
        return ClaudeSessions.running(files) { pid in
            guard kill(pid, 0) == 0 || errno == EPERM else { return false }
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            return String(cString: path).lowercased().contains("claude")
        }
    }

    /// Brings the terminal tab the session is open in to the front: Warp's
    /// own link to the tab, Terminal's tab by its device, else the app it runs
    /// in. Nil on success, else what's wrong.
    static func focus(pid: Int32) -> String? {
        let env = environment(pid)
        // Warp gives every shell a link that jumps to its tab.
        if let link = env["WARP_FOCUS_URL"], let url = URL(string: link), url.scheme == "warp", url.host == "session" {
            guard NSWorkspace.shared.open(url) else { return "Couldn't switch Warp to it." }
            bringWarpForward()
            return nil
        }
        if env["TERM_PROGRAM"] == "Apple_Terminal", let tty = tty(of: pid) {
            let script = """
                tell application "Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is "\(tty)" then
                                set selected of t to true
                                set index of w to 1
                                activate
                                return "ok"
                            end if
                        end repeat
                    end repeat
                end tell
                return "none"
                """
            var error: NSDictionary?
            if NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue == "ok" { return nil }
        }
        // Otherwise the app it runs in, to the front.
        var p = pid
        for _ in 0..<12 {
            guard let parent = parent(of: p), parent > 1 else { break }
            if let app = NSRunningApplication(processIdentifier: parent), app.activationPolicy == .regular {
                app.activate()
                return nil
            }
            p = parent
        }
        return "It's open on the Mac, in a window PocketDeck can't bring forward."
    }

    /// Warp switches tabs inside its window but doesn't always show it: the
    /// window can be minimised, on another desktop, or behind the app in front.
    /// Once it has switched, its window (the one now focused) is brought out
    /// and forward, as the Windows page does.
    private static func bringWarpForward(after delay: TimeInterval = 0.4) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: warp).first else { return }
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.5)
            var window: CFTypeRef?
            if AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &window) == .success
                || AXUIElementCopyAttributeValue(ax, kAXMainWindowAttribute as CFString, &window) == .success,
               let window, CFGetTypeID(window) == AXUIElementGetTypeID() {
                WindowList.front(window as! AXUIElement, app)
            } else {
                app.activate()
            }
        }
    }

    /// Quits Claude and closes its terminal tab, as closing the tab by hand
    /// would; the conversation stays saved. Claude is asked first and given a
    /// few seconds to save, then the tab's shell is hung up, which closes it.
    static func close(pid: Int32) -> String? {
        let shell = parent(of: pid).flatMap { p -> Int32? in
            // Only the shell in the same terminal: a tab, not whatever else started Claude.
            guard p > 1, let name = name(of: p), ClaudeSessions.isShell(name), tty(of: p) != nil, tty(of: p) == tty(of: pid) else { return nil }
            return p
        }
        guard kill(pid, SIGTERM) == 0 else { return "Couldn't close it: it may have just ended." }
        guard let shell else { return nil }
        DispatchQueue.global().async {
            for _ in 0..<50 where kill(pid, 0) == 0 { usleep(100_000) }
            // Still this tab's shell (not a new process given its number)?
            if let name = name(of: shell), ClaudeSessions.isShell(name) { kill(shell, SIGHUP) }
        }
        return nil
    }

    /// Another of your processes' environment (KERN_PROCARGS2: argc, the
    /// program, its arguments, then the environment).
    static func environment(_ pid: Int32) -> [String: String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [:] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [:] }
        let argc = Int(buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var i = 4
        func skipString() { while i < size, buf[i] != 0 { i += 1 } }
        skipString() // the program's path
        while i < size, buf[i] == 0 { i += 1 }
        for _ in 0..<argc { skipString(); i += 1 }
        var env: [String: String] = [:]
        while i < size, buf[i] != 0 {
            let start = i
            skipString()
            let entry = String(decoding: buf[start..<i], as: UTF8.self)
            if let eq = entry.firstIndex(of: "=") { env[String(entry[..<eq])] = String(entry[entry.index(after: eq)...]) }
            i += 1
        }
        return env
    }

    private static func info(_ pid: Int32) -> kinfo_proc? {
        var k = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&mib, 4, &k, &size, nil, 0) == 0 && size > 0 ? k : nil
    }

    private static func parent(of pid: Int32) -> Int32? { info(pid).map { $0.kp_eproc.e_ppid } }

    private static func name(of pid: Int32) -> String? {
        info(pid).map { k in withUnsafeBytes(of: k.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
    }

    /// The process's terminal, as /dev/ttys005.
    private static func tty(of pid: Int32) -> String? {
        guard let dev = info(pid)?.kp_eproc.e_tdev, dev != -1, let name = devname(dev, S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }

    /// One shell word, whatever it holds.
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// A TOML basic string's inside.
    static func toml(_ s: String) -> String {
        s.unicodeScalars.map { c -> String in
            switch c {
            case "\\": return "\\\\"
            case "\"": return "\\\""
            case _ where c.value < 0x20 || c.value == 0x7F: return String(format: "\\u%04X", c.value)
            default: return String(c)
            }
        }.joined()
    }
}
