import AppKit
import DeskCore

/// Commands from paired phones, and what Desk sends without being asked.
final class Handler: CommandHandler {
    private let hub: Hub
    private let apps = Apps()
    private lazy var windows = WindowList(apps: apps)
    private let mouse = Mouse()
    private let volume = Volume()
    private let stats = StatsSampler()
    private let sensors = Sensors()
    private(set) lazy var games = GameWatch(hub: hub)
    private lazy var widgets = Widgets(hub: hub)
    private let media = NowPlaying()
    /// The window list as last sent. Commands may only name these.
    private var lastWindows: [WinItem] = []
    private var timers: [Timer] = []

    /// For the menu: a setting that keeps YouTube off the phone, if any.
    var mediaHint: String? { media.hint }
    var spotifyLikes: SpotifyLikes { media.spotifyLikes }

    init(hub: Hub) {
        self.hub = hub
        volume.changed = { [weak self] level, muted in
            self?.hub.broadcast(["t": "volume_state", "level": level, "muted": muted])
        }
        // A new cover goes out just before the state that names it, so no phone has to ask.
        media.cover = { [weak self] key, jpeg in
            self?.hub.broadcast(["t": "icon", "key": key, "png": jpeg.base64EncodedString()])
        }
        media.changed = { [weak self] state in self?.hub.broadcast(state) }
    }

    func start() {
        media.start()
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watchWindows() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.everySecond() })
    }

    func onPaired(_ c: Connection) {
        c.send(["t": "windows", "items": lastWindows.map(\.json)])
        if let level = volume.level { c.send(["t": "volume_state", "level": level, "muted": volume.muted]) }
        if let key = media.current["art"] as? String, let jpeg = media.art(key) {
            c.send(["t": "icon", "key": key, "png": jpeg.base64EncodedString()])
        }
        c.send(media.current)
        if let game = games.current { c.send(game.json) }
    }

    /// Whether a game is on, every second; and while a phone watches the
    /// stats, `stats` and then `system` to the phones watching.
    private func everySecond() {
        let watched = hub.subscribers > 0
        let (gpu, cpuTemp, gpuTemp) = watched ? sensors.stats() : (sensors.gpuLoad(), nil, nil)
        games.tick(gpuLoad: gpu, watched: watched)
        guard watched else { return }
        // Counted only while the game is in front: in the background it draws little or nothing.
        let inFront = games.current.map { $0.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier } ?? false
        let frames = inFront ? games.frames.count() : nil
        var note: String?
        if games.current != nil && frames == nil {
            note = !FrameCounter.allowed ? "Turn on Game FPS in PocketDeck's menu on the Mac" : inFront ? nil : "FPS shows while the game is in front"
        }
        hub.toSubscribers(stats.sample(gpu: gpu, cpuTemp: cpuTemp, gpuTemp: gpuTemp, fps: frames?.fps, fpsNote: note))
        var system = sensors.system()
        if let slowest = frames?.slowestMs { system["frameMsMax"] = (slowest * 10).rounded() / 10 }
        hub.toSubscribers(system)
    }

    func onCommand(from c: Connection, _ m: Msg) {
        let t = m["t"] as? String ?? ""
        func fail(_ message: String) { c.send(["t": "error", "message": message]) }

        switch t {
        case "apps_get":
            c.send(["t": "apps", "items": apps.catalogue(rescan: true).map { ["id": $0.id, "name": $0.name, "icon": $0.icon] }])

        case "launch":
            guard let id = m["id"] as? String, let app = apps.find(id) else { return fail("That app isn't on the Mac's list any more.") }
            // Already in front: a second tap minimises it, and a third brings it back.
            let url = app.url.standardizedFileURL
            if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL == url }),
               windows.tapApp(running) { return }
            apps.launch(app) { ok in if !ok { fail("Couldn't start \(app.name).") } }

        case "icon_get":
            guard let key = m["key"] as? String, let png = media.art(key) ?? apps.png(key) else { return }
            c.send(["t": "icon", "key": key, "png": png.base64EncodedString()])

        case "media_like":
            guard let liked = m["liked"] as? Bool else { return }
            media.setLiked(liked) { problem in if let problem { fail(problem) } }

        case "media_seek":
            if let to = (m["position"] as? NSNumber)?.doubleValue { media.seek(to: to) }

        case "window":
            guard let hwnd = m["hwnd"] as? Int, let op = m["op"] as? String else { return }
            do {
                // A stale id: the phone's list is out of date, so send it a fresh one.
                if try !windows.apply(hwnd, op: op) {
                    lastWindows = WinItem.keep(lastWindows, windows.list())
                    c.send(["t": "windows", "items": lastWindows.map(\.json)])
                }
            } catch { fail("That window action isn't supported.") }

        case "mouse":
            guard let op = m["op"] as? String else { return }
            let clamp = { (v: Any?) in min(2000, max(-2000, v as? Int ?? 0)) }
            mouse.apply(op: op, dx: clamp(m["dx"]), dy: clamp(m["dy"]))

        case "keys":
            guard let combo = m["combo"] as? String, let parsed = try? KeyCombo.parse(combo) else { return fail("That shortcut isn't valid on the Mac.") }
            Keyboard.press(parsed)

        case "media":
            guard let op = m["op"] as? String, let key = try? KeyCombo.mediaKey(op) else { return fail("That media key isn't on the Mac.") }
            // With nothing playing, the play key would open Music: start the music app last used instead.
            if op == "playpause", media.stopped {
                if let problem = media.startMusic() { fail(problem) }
                return
            }
            Keyboard.media(key)

        case "volume":
            guard let level = volume.level else { return fail("This sound output has no volume control.") }
            do {
                let next = try VolumeStep.next(m["op"] as? String ?? "", level: level, muted: volume.muted, to: (m["level"] as? NSNumber)?.doubleValue)
                if next.muted != volume.muted { volume.set(muted: next.muted) }
                if next.level != level { volume.set(level: next.level) }
                // Core Audio's change listener tells every phone.
            } catch { fail("That volume action isn't supported.") }

        case "commands_get":
            c.send(["t": "commands", "items": [Any]()])

        case "widget_sub", "claude_switch", "claude_start", "claude_close", "repo_open":
            widgets.on(c, m)

        case "system_sub":
            break // the system controls page isn't on the Mac yet: it stays empty

        default:
            fail("That isn't on the Mac yet.")
        }
    }

    /// Twice a second: the window list to every phone, if it changed.
    private func watchWindows() {
        guard hub.connected > 0 else { return }
        let list = WinItem.keep(lastWindows, windows.list())
        guard list != lastWindows else { return }
        lastWindows = list
        hub.broadcast(["t": "windows", "items": list.map(\.json)])
    }
}
