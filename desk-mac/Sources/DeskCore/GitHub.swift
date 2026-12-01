import CryptoKit
import Foundation

/// The signed-in user's year of contributions and their repositories, from
/// the GitHub CLI's reply to `query` (as Desk on Windows reads it).
public enum GitHub {
    public static let query = "query { viewer { login followers { totalCount } "
        + "contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { date weekday contributionLevel } } } } "
        + "repositories(first: 100, ownerAffiliations: OWNER, orderBy: {field: PUSHED_AT, direction: DESC}) "
        + "{ totalCount nodes { name url isPrivate stargazerCount pushedAt primaryLanguage { name color } } } } }"

    public static let nothing: Msg = ["t": "github", "available": false, "login": "", "total": 0, "followers": 0,
                                      "repoCount": 0, "from": "", "weeks": [String](), "repos": [Any]()]

    /// The `github` message, and each listed repository's address by its id
    /// (addresses stay on the Mac; only github.com ones are ever listed).
    public static func parse(_ json: Data?) -> (message: Msg, urls: [String: String]) {
        guard let json, let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
              let me = (root["data"] as? [String: Any])?["viewer"] as? [String: Any],
              let calendar = (me["contributionsCollection"] as? [String: Any])?["contributionCalendar"] as? [String: Any],
              let repositories = me["repositories"] as? [String: Any] else { return (nothing, [:]) }

        var weeks: [String] = [], from = ""
        for week in calendar["weeks"] as? [[String: Any]] ?? [] {
            var days = Array(".......")
            for day in week["contributionDays"] as? [[String: Any]] ?? [] {
                if from.isEmpty { from = day["date"] as? String ?? "" }
                if let weekday = day["weekday"] as? Int, (0..<7).contains(weekday) {
                    days[weekday] = level(day["contributionLevel"] as? String)
                }
            }
            weeks.append(String(days))
        }

        var urls: [String: String] = [:], repos: [Msg] = []
        for r in repositories["nodes"] as? [[String: Any]] ?? [] {
            guard let url = r["url"] as? String, url.hasPrefix("https://github.com/") else { continue }
            let id = hash("repo:" + url)
            urls[id] = url
            let language = r["primaryLanguage"] as? [String: Any]
            let pushed = (r["pushedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
            repos.append([
                "id": id, "name": r["name"] as? String ?? "", "private": r["isPrivate"] as? Bool ?? false,
                "stars": r["stargazerCount"] as? Int ?? 0,
                "language": language?["name"] as? String ?? NSNull(), "color": language?["color"] as? String ?? NSNull(),
                "pushedAt": pushed.map { Int($0.timeIntervalSince1970) } ?? NSNull(),
            ])
        }
        return (["t": "github", "available": true, "login": me["login"] as? String ?? "",
                 "total": calendar["totalContributions"] as? Int ?? 0,
                 "followers": (me["followers"] as? [String: Any])?["totalCount"] as? Int ?? 0,
                 "repoCount": repositories["totalCount"] as? Int ?? 0,
                 "from": from, "weeks": weeks, "repos": repos], urls)
    }

    static func level(_ s: String?) -> Character {
        switch s {
        case "FIRST_QUARTILE": return "1"
        case "SECOND_QUARTILE": return "2"
        case "THIRD_QUARTILE": return "3"
        case "FOURTH_QUARTILE": return "4"
        default: return "0"
        }
    }

    /// The same 12 characters as Desk on Windows.
    static func hash(_ s: String) -> String {
        Insecure.SHA1.hash(data: Data(s.lowercased().utf8)).map { String(format: "%02x", $0) }.joined().prefix(12).description
    }
}
