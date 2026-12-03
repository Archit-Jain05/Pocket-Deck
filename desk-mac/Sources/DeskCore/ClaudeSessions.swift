import Foundation

/// A Claude Code chat that can be reopened. Folder stays on the Mac.
public struct ClaudeSession: Equatable {
    public let id: String, name: String, folder: String
    public init(id: String, name: String, folder: String) { self.id = id; self.name = name; self.folder = folder }
}

/// Reading Claude Code's session files (JSON lines), as Desk on Windows does.
public enum ClaudeSessions {
    public static let max = 200 // keeps the message small; far more than anyone scrolls
    static let nameLength = 80

    /// How Claude Code names a folder's project directory: other characters become '-'.
    public static func project(of cwd: String) -> String {
        String(cwd.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }

    /// The folder to reopen a session from: the one it is kept under (since
    /// `claude --resume` only looks there), else the first folder it records.
    public static func folder(in lines: [String], project: String) -> String? {
        var first: String?
        for line in lines where line.contains("\"cwd\"") {
            guard let cwd = parse(line)?["cwd"] as? String else { continue }
            if Self.project(of: cwd).caseInsensitiveCompare(project) == .orderedSame { return cwd }
            first = first ?? cwd
        }
        return first
    }

    /// The session's name as the lines last gave it: yours (/rename), else
    /// Claude's title, else the agent's. Nil if it has none yet.
    public static func name(in lines: [String]) -> String? {
        var custom: String?, ai: String?, agent: String?
        // Chat lines can be megabytes: only look inside the ones that may name it.
        for line in lines where line.contains("-title\"") || line.contains("\"agent-name\"") {
            guard let o = parse(line) else { continue }
            switch o["type"] as? String {
            case "custom-title": custom = tidy(o["customTitle"]) ?? custom
            case "ai-title": ai = tidy(o["aiTitle"]) ?? ai
            case "agent-name": agent = tidy(o["agentName"]) ?? agent
            default: break
            }
        }
        return custom ?? ai ?? agent
    }

    /// Where Claude Code carried this chat on to (a new session file). Nil if
    /// it didn't, or if the chat has been picked up here again since.
    public static func continuedIn(_ lines: [String]) -> String? {
        var into: String?
        for line in lines {
            let marker = line.contains("\"continued-in\"")
            if !marker && (into == nil || !(line.contains("\"user\"") || line.contains("\"assistant\""))) { continue }
            guard let o = parse(line) else { continue }
            switch o["type"] as? String {
            case "continued-in": into = o["continuedInSessionId"] as? String
            case "user", "assistant": into = nil
            default: break
            }
        }
        return into
    }

    /// Leaves out the chats whose continuation is on the list.
    public static func current(_ all: [(session: ClaudeSession, continuedIn: String?)]) -> [ClaudeSession] {
        let listed = Set(all.map(\.session.id))
        return all.filter { $0.continuedIn.map { !listed.contains($0) } ?? true }.map(\.session)
    }

    /// A terminal's shell, by its process name (a login shell's starts with "-").
    public static func isShell(_ name: String) -> Bool {
        let bare = name.hasPrefix("-") ? String(name.dropFirst()) : name
        return ["zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu", "xonsh", "elvish"].contains(bare)
    }

    /// The sessions open in a terminal now, from Claude Code's own register
    /// (~/.claude/sessions/<pid>.json, one per running Claude): session id →
    /// its process. Background sessions have no terminal and aren't counted;
    /// a file whose process is gone, or is no longer Claude, is skipped.
    public static func running(_ files: [Data], isClaude: (Int32) -> Bool) -> [String: Int32] {
        var out: [String: Int32] = [:]
        for data in files {
            guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let pid = (j["pid"] as? NSNumber)?.int32Value, pid > 1,
                  let id = j["sessionId"] as? String, isSessionId(id),
                  (j["kind"] as? String ?? "interactive") == "interactive", isClaude(pid) else { continue }
            out[id] = pid
        }
        return out
    }

    public static func isSessionId(_ s: String) -> Bool {
        UUID(uuidString: s) != nil && s.count == 36
    }

    static func parse(_ line: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] // nil for a cut-off line
    }

    static func tidy(_ v: Any?) -> String? {
        let line = (v as? String ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(nameLength))
    }
}
