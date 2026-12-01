import Foundation

/// `cswap list --json`, cut down to what the desktop widget shows (as Desk on
/// Windows does). Emails are reduced to their local part and nothing else
/// about an account is kept.
public enum AiLimits {
    static let rows = 4 // as many as the widget has

    /// The `ai_limits` message. Not available if cswap printed anything but its JSON.
    public static func message(fromCswap output: Data?) -> Msg {
        guard let output, let root = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any],
              let accounts = root["accounts"] as? [Any] else {
            return ["t": "ai_limits", "available": false, "accounts": [Any]()]
        }
        let items = accounts.compactMap { $0 as? [String: Any] }.prefix(rows).map(account)
        return ["t": "ai_limits", "available": true, "accounts": Array(items)]
    }

    static func account(_ a: [String: Any]) -> Msg {
        let name = String((a["email"] as? String ?? "").split(separator: "@", omittingEmptySubsequences: false).first ?? "")
        let usage = a["usageStatus"] as? String == "ok" ? a["usage"] as? [String: Any] : nil
        return [
            "name": name.isEmpty ? "account" : name,
            "active": a["active"] as? Bool ?? false,
            "fiveHour": window(usage?["fiveHour"]),
            "week": window(usage?["sevenDay"]),
            "number": a["number"] as? Int ?? 0,
        ]
    }

    static func window(_ w: Any?) -> Any {
        guard let w = w as? [String: Any], let pct = (w["pct"] as? NSNumber)?.doubleValue else { return NSNull() }
        let resets: Any = (w["resetsAt"] as? String).flatMap(unixSeconds) ?? NSNull()
        return ["pct": pct, "resetsAt": resets]
    }

    /// "2026-09-26T22:40:00.095413+00:00" → Unix seconds. The fraction is dropped
    /// (the formatter only takes milliseconds).
    static func unixSeconds(_ iso: String) -> Int? {
        let whole = iso.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: whole).map { Int($0.timeIntervalSince1970) }
    }
}
