import Foundation

/// What counts as a game on the Mac, as on Windows. Apps are named by bundle
/// identifier (or path, for one without).
public struct GameRules {
    /// Folders games install into: an app inside one is a game.
    public var folders: [String]
    /// Marked "This is a game" / "Not a game" in the menu.
    public var always: Set<String>
    public var never: Set<String>

    public init(folders: [String], always: Set<String> = [], never: Set<String> = []) {
        self.folders = folders
        self.always = always
        self.never = never
    }

    /// Browsers, players, launchers and the Mac's own: never a game, however busy the GPU.
    public static let defaultNever: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.brave.Browser",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.apple.Music", "com.apple.TV",
        "com.spotify.client", "org.videolan.vlc", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "com.hnc.Discord",
        "com.obsproject.obs-studio", "com.valvesoftware.steam", "com.epicgames.EpicGamesLauncher", "in.architjain.pocketdeck.desk",
    ]

    /// Where Steam and Epic put games on a Mac.
    public static func libraries(home: String) -> [String] {
        [home + "/Library/Application Support/Steam/steamapps/common", "/Users/Shared/Epic Games", home + "/Applications/Epic Games"]
    }
}

/// The app in front, as far as telling a game goes.
public struct FrontApp: Equatable {
    public var pid: Int32
    public var id: String // bundle identifier, else the path
    public var name: String
    public var path: String
    /// Its Info.plist's LSApplicationCategoryType, such as public.app-category.action-games.
    public var category: String?
    /// A window of its covers a whole screen.
    public var coversScreen: Bool

    public init(pid: Int32, id: String, name: String, path: String, category: String? = nil, coversScreen: Bool = false) {
        self.pid = pid
        self.id = id
        self.name = name
        self.path = path
        self.category = category
        self.coversScreen = coversScreen
    }
}

public struct GameSample {
    public var at: Date
    public var front: FrontApp?
    public var gpuLoad: Double? // 0..100
    public var running: Set<Int32>

    public init(at: Date, front: FrontApp?, gpuLoad: Double?, running: Set<Int32>) {
        self.at = at
        self.front = front
        self.gpuLoad = gpuLoad
        self.running = running
    }
}

public struct GameEvent: Equatable {
    public var state: String // started, ended
    public var name: String
    public var pid: Int32

    public var json: Msg { ["t": "game", "state": state, "name": name, "pid": Int(pid)] }
}

/// Fed a sample every second; says when a game starts and ends. A game starts
/// once it has been in front for 3 seconds, and ends when it quits or is
/// marked "Not a game"; going to the background doesn't end it.
public final class GameDetector {
    static let settle: TimeInterval = 3

    public var rules: GameRules
    private var game: (pid: Int32, id: String, name: String)?
    private var candidate: (pid: Int32, since: Date)?

    public init(rules: GameRules) { self.rules = rules }

    /// The game on now, as the message a phone that pairs mid-game needs.
    public var current: GameEvent? { game.map { GameEvent(state: "started", name: $0.name, pid: $0.pid) } }

    public func sample(_ s: GameSample) -> GameEvent? {
        if let g = game {
            if s.running.contains(g.pid) && !rules.never.contains(g.id) { return nil }
            game = nil
            candidate = nil
            return GameEvent(state: "ended", name: g.name, pid: g.pid)
        }
        guard let front = s.front, isCandidate(front, gpuLoad: s.gpuLoad) else {
            candidate = nil
            return nil
        }
        guard let c = candidate, c.pid == front.pid else {
            candidate = (front.pid, s.at)
            return nil
        }
        guard s.at.timeIntervalSince(c.since) >= Self.settle else { return nil }
        game = (front.pid, front.id, front.name)
        candidate = nil
        return current
    }

    public func isCandidate(_ app: FrontApp, gpuLoad: Double?) -> Bool {
        if app.id.isEmpty || rules.never.contains(app.id) { return false }
        return rules.always.contains(app.id)
            || rules.folders.contains { app.path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
            || (app.category?.lowercased().contains("games") ?? false)
            || (app.coversScreen && (gpuLoad ?? 0) >= 60)
    }
}
