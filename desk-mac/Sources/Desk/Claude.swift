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
