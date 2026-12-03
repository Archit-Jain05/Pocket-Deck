import AppKit
import CoreMedia
import DeskCore
import ScreenCaptureKit

/// The game's frame rate. macOS lets no app see another's frames, so this
/// counts how often the game's window shows a new one, captured by
/// ScreenCaptureKit at a postage-stamp size: what's on screen, capped at the
/// display's refresh like any FPS counter's display. Needs Screen Recording,
/// which the menu asks for; runs only while a game is on and a phone watches.
final class FrameCounter: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "in.architjain.pocketdeck.frames")
    private var stream: SCStream?
    private var watching: pid_t?
    private var starting = false

    // On `queue`: when each new frame arrived since the last count, and the one before them.
    private var arrivals: [Double] = []
    private var previous: Double?
    private var lastCount = Date()

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Starts counting the game's frames, or stops (nil).
    func watch(_ pid: pid_t?) {
        guard pid != watching || (pid != nil && stream == nil && !starting) else { return }
        stop()
        watching = pid
        guard let pid, Self.allowed else { return }
        starting = true
        Task { @MainActor in
            defer { self.starting = false }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false),
                  self.watching == pid else { return }
            // Its biggest ordinary window: the one the game draws in.
            let windows = content.windows.filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width >= 200 && $0.frame.height >= 150 }
            guard let window = windows.max(by: { ($0.isOnScreen ? 1 : 0, $0.frame.width * $0.frame.height) < ($1.isOnScreen ? 1 : 0, $1.frame.width * $1.frame.height) }) else { return }
            let config = SCStreamConfiguration()
            config.width = 96
            config.height = max(2, Int(96 * window.frame.height / window.frame.width))
            config.minimumFrameInterval = CMTime(value: 1, timescale: 240)
            config.queueDepth = 4
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: self)
            do {
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                try await s.startCapture()
                if self.watching == pid { self.stream = s } else { try? await s.stopCapture() }
            } catch {
                NSLog("PocketDeck: can't count the game's frames: \(error)")
            }
        }
    }

    private func stop() {
        if let s = stream { Task { try? await s.stopCapture() } }
        stream = nil
        watching = nil
        queue.async {
            self.arrivals = []
            self.previous = nil
        }
    }

    /// Frames a second since the last call, and the longest gap between two of them in ms.
    func count() -> (fps: Double, slowestMs: Double?)? {
        guard stream != nil else { return nil }
        return queue.sync {
            let now = Date()
            defer {
                previous = arrivals.last ?? previous
                arrivals = []
                lastCount = now
            }
            let seconds = max(now.timeIntervalSince(lastCount), 0.2)
            var gaps: [Double] = []
            var before = previous
            for t in arrivals {
                if let b = before { gaps.append(t - b) }
                before = t
            }
            return (Double(arrivals.count) / seconds, gaps.max().map { $0 * 1000 })
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return } // .idle: nothing changed
        arrivals.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            guard self.stream === stream else { return }
            self.stream = nil // tried again on the next watch
        }
    }
}

/// Once a second: is a game on? Tells the phones when one starts and ends,
/// as Windows does, and keeps the frame counter on the game while a phone watches.
final class GameWatch {
    private let hub: Hub
    private let detector: GameDetector
    let frames = FrameCounter()
    private var categories: [String: String?] = [:] // bundle id → LSApplicationCategoryType

    /// The last app in front that wasn't PocketDeck: what "This is a game" acts on.
    private(set) var lastFront: (id: String, name: String)?

    private static let alwaysKey = "alwaysGames", neverKey = "neverGames"

    init(hub: Hub) {
        self.hub = hub
        let d = UserDefaults.standard
        detector = GameDetector(rules: GameRules(
            folders: GameRules.libraries(home: NSHomeDirectory()),
            always: Set(d.stringArray(forKey: Self.alwaysKey) ?? []),
            never: GameRules.defaultNever.union(d.stringArray(forKey: Self.neverKey) ?? [])))
    }

    var current: GameEvent? { detector.current }

    /// "This is a game" (true) or "Not a game" (false) for the last app in front.
    func mark(isGame: Bool) {
        guard let id = lastFront?.id else { return }
        let d = UserDefaults.standard
        var always = Set(d.stringArray(forKey: Self.alwaysKey) ?? []), never = Set(d.stringArray(forKey: Self.neverKey) ?? [])
        if isGame { always.insert(id); never.remove(id) } else { never.insert(id); always.remove(id) }
        d.set(Array(always), forKey: Self.alwaysKey)
        d.set(Array(never), forKey: Self.neverKey)
        detector.rules.always = always
        detector.rules.never = GameRules.defaultNever.union(never)
    }

    func tick(gpuLoad: Double?, watched: Bool) {
        let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let front = frontApp()
        if let front { lastFront = (front.id, front.name) }
        if let e = detector.sample(GameSample(at: Date(), front: front, gpuLoad: gpuLoad, running: running)) {
            hub.broadcast(e.json)
        }
        frames.watch(watched ? detector.current?.pid : nil)
    }

    private func frontApp() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(), let url = app.bundleURL ?? app.executableURL else { return nil }
        let id = app.bundleIdentifier ?? url.path
        if categories[id] == nil { categories[id] = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }
        return FrontApp(pid: app.processIdentifier, id: id, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent,
                        path: url.path, category: categories[id] ?? nil, coversScreen: Self.coversScreen(app.processIdentifier))
    }

    /// A window of the app's as big as a whole screen (window bounds need no permission).
    private static func coversScreen(_ pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map(\.frame.size)
        return list.contains { w in
            guard w[kCGWindowOwnerPID as String] as? Int32 == pid, w[kCGWindowLayer as String] as? Int == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], let width = b["Width"], let height = b["Height"] else { return false }
            return screens.contains { width >= $0.width && height >= $0.height }
        }
    }
}
