import AppKit
import ApplicationServices
import DeskCore

/// The CGWindowID behind an Accessibility window element (private, but stable for years).
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// The Mac's windows, read and moved through the Accessibility API, which
/// needs the Accessibility permission and nothing more (no screen recording).
final class WindowList {
    private let apps: Apps
    private var elements: [Int: (AXUIElement, NSRunningApplication)] = [:]

    init(apps: Apps) { self.apps = apps }

    /// Standard windows of regular apps: front app first, then the rest.
    func list() -> [WinItem] {
        var items: [WinItem] = []
        var found: [Int: (AXUIElement, NSRunningApplication)] = [:]
        let front = NSWorkspace.shared.frontmostApplication
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let ordered = running.sorted { a, _ in a == front }
        for app in ordered {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.25) // a hung app mustn't stall the list
            let focused: AXUIElement? = attribute(axApp, kAXFocusedWindowAttribute)
            let windows: [AXUIElement] = attribute(axApp, kAXWindowsAttribute) ?? []
            for w in windows {
                guard (attribute(w, kAXSubroleAttribute) as String?) == (kAXStandardWindowSubrole as String) else { continue }
                var wid: CGWindowID = 0
                guard _AXUIElementGetWindow(w, &wid) == .success, wid != 0 else { continue }
                let minimised = (attribute(w, kAXMinimizedAttribute) as Bool?) ?? false
                let title = (attribute(w, kAXTitleAttribute) as String?) ?? ""
                let active = app == front && !minimised && focused.map { CFEqual($0, w) } == true
                found[Int(wid)] = (w, app)
                items.append(WinItem(
                    hwnd: Int(wid), title: title.isEmpty ? (app.localizedName ?? "") : title,
                    exe: app.bundleURL?.lastPathComponent ?? (app.localizedName ?? ""),
                    icon: apps.key(for: app), active: active, minimised: minimised))
            }
        }
        elements = found
        return items
    }

    /// False if the window is gone (the phone's list is stale).
    func apply(_ hwnd: Int, op: String) throws -> Bool {
        guard let (w, app) = elements[hwnd] else { return false }
        switch op {
        case "front": Self.front(w, app)
        case "minimise": AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        case "toggle":
            let minimised = (attribute(w, kAXMinimizedAttribute) as Bool?) ?? false
            let focused: AXUIElement? = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute)
            if app.isActive && !minimised && focused.map({ CFEqual($0, w) }) == true {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            } else {
                Self.front(w, app)
            }
        case "close":
            if let button: AXUIElement = attribute(w, kAXCloseButtonAttribute) {
                AXUIElementPerformAction(button, kAXPressAction as CFString)
            }
        default: throw ProtocolError("Unknown window op: \(op)")
        }
        return true
    }

    /// The windows each app's tile last minimised, to bring back on the next tap.
    private var putAway: [pid_t: [AXUIElement]] = [:]

    /// A tap on a running app's tile. True if it was handled here (its windows
    /// minimised, or the ones the last tap minimised brought back); false to
    /// open it as usual.
    func tapApp(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        let minimised = { (w: AXUIElement) in (self.attribute(w, kAXMinimizedAttribute) as Bool?) ?? false }
        let standard = ((attribute(axApp, kAXWindowsAttribute) as [AXUIElement]?) ?? []).filter {
            (attribute($0, kAXSubroleAttribute) as String?) == (kAXStandardWindowSubrole as String)
        }
        let showing = standard.filter { !minimised($0) } // front to back
        let away = (putAway[pid] ?? []).filter { w in minimised(w) && standard.contains { CFEqual($0, w) } }
        switch AppTap.decide(inFront: app.isActive, showing: showing.count, putAway: away.count) {
        case .minimise:
            for w in showing { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
            putAway[pid] = showing
            return true
        case .restore:
            for w in away.reversed() { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            Self.front(away[0], app) // the one that was in front, on top again
            putAway[pid] = nil
            return true
        case .open:
            putAway[pid] = nil
            return false
        }
    }

    /// Unminimised, raised, and its app brought to the front.
    static func front(_ w: AXUIElement, _ app: NSRunningApplication) {
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app.activate()
    }

    private func attribute<T>(_ e: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
