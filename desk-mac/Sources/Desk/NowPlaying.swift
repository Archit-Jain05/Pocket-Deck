import AppKit
import CryptoKit
import DeskCore

/// What's playing: Spotify, Music, and YouTube tabs in Chrome-type browsers
/// and Safari, each asked through AppleScript once a second (macOS asks once
/// whether PocketDeck may control each app). The system-wide now-playing info
/// is closed to other apps since macOS 15.4, so players are asked one by one.
/// An app that isn't running is never asked (asking would launch it).
final class NowPlaying {
    /// One player's track as last asked.
    struct Track {
        var app: String // shown on the phone
        var bundle: String
        var playing: Bool
        var title: String, artist: String
        var position: Double, duration: Double
        var id: String // names the cover, and finds the tab to seek
        var cover: URL? // nil for Music, which hands the picture over
        var liked: Bool? = nil // nil: the player can't tell
    }

    static let spotify = "com.spotify.client", music = "com.apple.Music", safari = "com.apple.Safari"
    /// Browsers that take Chrome's AppleScript.
    static let chromes = ["com.google.Chrome": "Chrome", "com.brave.Browser": "Brave",
                          "com.microsoft.edgemac": "Edge", "company.thebrowser.Browser": "Arc"]

    /// A new state worth telling the phones: a new track, play/pause, or a jump.
    var changed: ((Msg) -> Void)?
    /// A new cover (key, JPEG): sent before the state that names it.
    var cover: ((String, Data) -> Void)?

    private(set) var current: Msg = NowPlaying.stopped
    private var shown: Track?
    private var sentAt = Date()
    private var covers: [String: Data] = [:]
    private var coverFor = ""
    private var timer: Timer?
    /// Spotify's likes, once connected from the menu bar.
    let spotifyLikes = SpotifyLikes()
    /// Per browser: what the person has to allow before its tabs can be read.
    private var blocked: [String: String] = [:]

    static let stopped: Msg = ["t": "media_state", "state": "stopped", "title": "", "artist": "", "app": "",
                               "position": 0.0, "duration": 0.0, "canSeek": false, "art": NSNull()]

    /// For the menu: a setting that keeps YouTube from showing, if any.
    var hint: String? { blocked.values.sorted().first }

    /// The music app last seen playing, to start again from the phone.
    private var lastPlayer = UserDefaults.standard.string(forKey: "lastPlayer") ?? NowPlaying.spotify {
        didSet { if lastPlayer != oldValue { UserDefaults.standard.set(lastPlayer, forKey: "lastPlayer") } }
    }

    var stopped: Bool { current["state"] as? String == "stopped" }

    /// Play pressed on the phone with nothing playing: the music app last
    /// used (Spotify, unless it was Music) resumes, opened in the background
    /// if it isn't running. Nil on success, else what's wrong.
    func startMusic() -> String? {
        let ws = NSWorkspace.shared
        guard let bundle = [lastPlayer, Self.spotify, Self.music].first(where: { ws.urlForApplication(withBundleIdentifier: $0) != nil }),
              let app = ws.urlForApplication(withBundleIdentifier: bundle) else { return "Neither Spotify nor Music is on the Mac." }
        if running(bundle) {
            play(bundle, tries: 4)
        } else {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = true
            ws.openApplication(at: app, configuration: config) { _, error in
                DispatchQueue.main.async { if error == nil { self.play(bundle, tries: 30) } }
            }
        }
        return nil
    }

    /// Asks it to play until it says it is (a freshly opened app takes a few seconds to be ready).
    private func play(_ bundle: String, tries: Int) {
        let state = run("""
            with timeout of 2 seconds
            tell application id "\(bundle)"
                play
                return player state as string
            end tell
            end timeout
            """)?.stringValue
        if state == "playing" { return poll() }
        if tries > 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.play(bundle, tries: tries - 1) } }
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    func art(_ key: String) -> Data? { covers[key] }

    /// Moves the shown player to `seconds`.
    func seek(to seconds: Double) {
        guard let t = shown, running(t.bundle) else { return }
        let to = max(0, seconds)
        switch t.bundle {
        case Self.spotify, Self.music:
            _ = run("tell application id \"\(t.bundle)\" to set player position to \(to)")
        default:
            guard !t.id.isEmpty else { return }
            let js = "document.querySelector('video').currentTime=\(to)"
            let exec = t.bundle == Self.safari ? "do JavaScript \"\(js)\" in tab ti of window wi" : "execute tab ti of window wi javascript \"\(js)\""
            _ = run("""
                with timeout of 2 seconds
                tell application id "\(t.bundle)"
                    repeat with wi from 1 to count of windows
                        set us to {}
                        try
                            set us to URL of tabs of window wi
                        end try
                        repeat with ti from 1 to count of us
                            set u to item ti of us
                            if u is not missing value and u contains "v=\(t.id)" then
                                \(exec)
                                return
                            end if
                        end repeat
                    end repeat
                end tell
                end timeout
                """)
        }
        poll()
    }

    /// AppleScript's true or false; nil for anything else (a property the app doesn't have).
    static func bool(_ d: NSAppleEventDescriptor?) -> Bool? {
        switch d?.descriptorType {
        case DescType(typeTrue): return true
        case DescType(typeFalse): return false
        case DescType(typeBoolean): return d?.booleanValue
        default: return nil
        }
    }

    /// The phone's heart: likes the shown track in its player, or takes the like
    /// back. `done` gets nil, or what went wrong.
    func setLiked(_ liked: Bool, done: @escaping (String?) -> Void) {
        guard let t = shown, t.liked != nil, running(t.bundle) else { return done("Nothing that can be liked is playing.") }
        switch t.bundle {
        case Self.spotify:
            spotifyLikes.set(t.id, liked: liked) { [weak self] problem in
                self?.poll()
                done(problem)
            }
        case Self.music:
            let ok = run("""
                with timeout of 2 seconds
                tell application id "\(Self.music)"
                    try
                        set favorited of current track to \(liked)
                    on error
                        set loved of current track to \(liked)
                    end try
                end tell
                end timeout
                """) != nil
            poll()
            done(ok ? nil : "Music didn't take that.")
        default:
            let js = YouTubeTab.likeScript(liked)
            let exec = t.bundle == Self.safari ? "do JavaScript \"\(js)\" in tab ti of window wi" : "execute tab ti of window wi javascript \"\(js)\""
            let result = run("""
                with timeout of 2 seconds
                tell application id "\(t.bundle)"
                    repeat with wi from 1 to count of windows
                        set us to {}
                        try
                            set us to URL of tabs of window wi
                        end try
                        repeat with ti from 1 to count of us
                            set u to item ti of us
                            if u is not missing value and u contains "v=\(t.id)" then return (\(exec))
                        end repeat
                    end repeat
                    return "gone"
                end tell
                end timeout
                """)?.stringValue
            // The page updates its button a moment later.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.poll() }
            done(result == "ok" ? nil : "YouTube's like button isn't there (signed in?).")
        }
    }

    private func running(_ bundle: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty }

    private func poll() {
        var tracks: [Track] = []
        if running(Self.spotify), let t = spotifyTrack() { tracks.append(t) }
        if running(Self.music), let t = musicTrack() { tracks.append(t) }
        for (bundle, name) in Self.chromes.sorted(by: { $0.key < $1.key }) where running(bundle) {
            tracks += tabs(bundle, name)
        }
        if running(Self.safari) { tracks += tabs(Self.safari, "Safari") }
        for gone in blocked.keys where !running(gone) { blocked[gone] = nil }

        // The one playing; else the one shown, paused; else any paused one.
        guard let t = tracks.first(where: \.playing)
            ?? tracks.first(where: { $0.bundle == shown?.bundle && $0.id == shown?.id })
            ?? tracks.first else {
            shown = nil
            return publish(Self.stopped)
        }
        shown = t
        if t.playing, t.bundle == Self.spotify || t.bundle == Self.music { lastPlayer = t.bundle }
        let key = "art:" + SHA256.hash(data: Data((t.bundle + t.id).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        var state: Msg = [
            "t": "media_state", "state": t.playing ? "playing" : "paused",
            "title": t.title, "artist": t.artist, "app": t.app,
            "position": t.position, "duration": t.duration, "canSeek": t.duration > 0,
            "art": covers[key] != nil ? key : NSNull(),
        ]
        if let liked = t.liked { state["liked"] = liked }
        publish(state)
        // After the new track is out: its cover follows when it's ready.
        if coverFor != key {
            coverFor = key
            fetchCover(t, key: key)
        }
    }

    private func spotifyTrack() -> Track? {
        guard let d = run("""
            with timeout of 2 seconds
            tell application id "\(Self.spotify)"
                set s to player state as string
                if s is "stopped" then return {s}
                set t to current track
                return {s, name of t, artist of t, duration of t, player position, artwork url of t, id of t}
            end tell
            end timeout
            """), d.numberOfItems >= 7 else { return nil }
        return Track(app: "Spotify", bundle: Self.spotify, playing: d.atIndex(1)?.stringValue == "playing",
                     title: d.atIndex(2)?.stringValue ?? "", artist: d.atIndex(3)?.stringValue ?? "",
                     position: d.atIndex(5)?.doubleValue ?? 0, duration: (d.atIndex(4)?.doubleValue ?? 0) / 1000, // ms
                     id: d.atIndex(7)?.stringValue ?? "", cover: Cover.allowed(d.atIndex(6)?.stringValue ?? ""),
                     liked: spotifyLikes.liked(d.atIndex(7)?.stringValue ?? "") { [weak self] in self?.poll() })
    }

    private func musicTrack() -> Track? {
        guard let d = run("""
            with timeout of 2 seconds
            tell application id "\(Self.music)"
                set s to player state as string
                if s is "stopped" then return {s}
                set t to current track
                set f to ""
                try
                    set f to favorited of t
                on error
                    try
                        set f to loved of t
                    end try
                end try
                return {s, name of t, artist of t, duration of t, player position, persistent ID of t, f}
            end tell
            end timeout
            """), d.numberOfItems >= 7 else { return nil }
        return Track(app: "Music", bundle: Self.music, playing: d.atIndex(1)?.stringValue == "playing",
                     title: d.atIndex(2)?.stringValue ?? "", artist: d.atIndex(3)?.stringValue ?? "",
                     position: d.atIndex(5)?.doubleValue ?? 0, duration: d.atIndex(4)?.doubleValue ?? 0,
                     id: d.atIndex(6)?.stringValue ?? "", cover: nil, liked: Self.bool(d.atIndex(7)))
    }

    /// The browser's YouTube tabs. Reading a page needs the browser's "Allow
    /// JavaScript from Apple Events"; without it the menu says where to turn it on.
    private func tabs(_ bundle: String, _ name: String) -> [Track] {
        let js = YouTubeTab.script
        let exec = bundle == Self.safari ? "do JavaScript \"\(js)\" in tab ti of window wi" : "execute tab ti of window wi javascript \"\(js)\""
        var error: NSDictionary?
        let list = run("""
            with timeout of 2 seconds
            tell application id "\(bundle)"
                set out to {}
                repeat with wi from 1 to count of windows
                    set us to {}
                    try
                        set us to URL of tabs of window wi
                    end try
                    repeat with ti from 1 to count of us
                        set u to item ti of us
                        if u is not missing value and (u contains "youtube.com/watch" or u contains "music.youtube.com") then
                            set end of out to (\(exec))
                        end if
                    end repeat
                end repeat
                return out
            end tell
            end timeout
            """, error: &error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            let message = error[NSAppleScript.errorMessage] as? String ?? ""
            if number == -1743 {
                blocked[bundle] = "Allow PocketDeck to control \(name): System Settings → Privacy & Security → Automation"
            } else if message.localizedCaseInsensitiveContains("JavaScript") {
                blocked[bundle] = bundle == Self.safari
                    ? "For YouTube in Safari: Develop menu → Allow JavaScript from Apple Events"
                    : "For YouTube in \(name): View → Developer → Allow JavaScript from Apple Events"
            }
            return []
        }
        blocked[bundle] = nil
        guard let list, list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).compactMap { i in
            guard let tab = list.atIndex(i)?.stringValue.flatMap(YouTubeTab.parse) else { return nil }
            return Track(app: tab.music ? "YouTube Music" : "YouTube", bundle: bundle, playing: tab.playing,
                         title: tab.title, artist: tab.artist, position: tab.position, duration: tab.duration,
                         id: tab.id, cover: tab.cover, liked: tab.liked)
        }
    }

    /// Sends when anything but the position changed, or the position isn't
    /// where playing on would have taken it (a seek).
    private func publish(_ m: Msg) {
        let fields = ["state", "title", "artist", "app", "duration", "art", "liked"]
        let same = fields.allSatisfy { "\(m[$0] ?? "")" == "\(current[$0] ?? "")" }
        if same {
            let was = current["position"] as? Double ?? 0, now = m["position"] as? Double ?? 0
            let expected = was + (current["state"] as? String == "playing" ? Date().timeIntervalSince(sentAt) : 0)
            if abs(now - expected) < 2.5 { return }
        }
        current = m
        sentAt = Date()
        changed?(m)
    }

    /// Music hands over the picture itself; the others name it by URL.
    private func fetchCover(_ t: Track, key: String) {
        if t.bundle == Self.music {
            if let data = run("tell application id \"\(Self.music)\" to get raw data of artwork 1 of current track")?.data {
                store(data, key)
            }
            return
        }
        guard let url = t.cover else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data else { return }
            DispatchQueue.main.async { self.store(data, key) }
        }.resume()
    }

    /// At most 384 px a side, as a JPEG, so the reply fits in a line.
    private func store(_ data: Data, _ key: String) {
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return }
        let side = min(384, max(image.size.width, image.size.height))
        let scale = side / max(image.size.width, image.size.height)
        let w = Int(image.size.width * scale), h = Int(image.size.height * scale)
        guard w > 0, h > 0, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
        covers = [key: jpeg] // only the latest: they change with every track
        cover?(key, jpeg)
        if coverFor == key { var m = current; m["art"] = key; current = m; sentAt = Date(); changed?(m) }
    }

    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        return run(source, error: &error)
    }

    private func run(_ source: String, error: inout NSDictionary?) -> NSAppleEventDescriptor? {
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
