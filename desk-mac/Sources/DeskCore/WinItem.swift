import Foundation

/// One window as the phone sees it. `hwnd` is the Mac's CGWindowID.
public struct WinItem: Equatable {
    public var hwnd: Int
    public var title: String
    public var exe: String
    public var icon: String
    public var active: Bool
    public var minimised: Bool

    public init(hwnd: Int, title: String, exe: String, icon: String, active: Bool, minimised: Bool) {
        (self.hwnd, self.title, self.exe, self.icon, self.active, self.minimised) = (hwnd, title, exe, icon, active, minimised)
    }

    public var json: Msg { ["hwnd": hwnd, "title": title, "exe": exe, "icon": icon, "active": active, "minimised": minimised] }

    /// Tiles keep the place they had; new windows go at the end (in the
    /// fresh order); closed ones drop out. Each item's state is the fresh one.
    public static func keep(_ shown: [WinItem], _ fresh: [WinItem]) -> [WinItem] {
        let byId = Dictionary(fresh.map { ($0.hwnd, $0) }, uniquingKeysWith: { a, _ in a })
        let kept = shown.compactMap { byId[$0.hwnd] }
        let known = Set(shown.map(\.hwnd))
        return kept + fresh.filter { !known.contains($0.hwnd) }
    }
}

/// Volume commands: a step is 5%, levels stay in 0...1.
public enum VolumeStep {
    public static let step = 0.05

    public static func next(_ op: String, level: Double, muted: Bool, to: Double?) throws -> (level: Double, muted: Bool) {
        switch op {
        case "up": return (min(1, level + step), muted)
        case "down": return (max(0, level - step), muted)
        case "mute": return (level, !muted)
        case "set":
            guard let to, !to.isNaN else { throw ProtocolError("set needs a level") }
            return (min(1, max(0, to)), muted)
        default: throw ProtocolError("Unknown volume op: \(op)")
        }
    }
}
