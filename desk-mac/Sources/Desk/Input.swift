import AppKit
import CoreGraphics
import DeskCore

/// Keys and media keys, posted as if typed. Needs the Accessibility permission.
enum Keyboard {
    static let source = CGEventSource(stateID: .hidSystemState)

    static func code(_ m: KeyCombo.Modifier) -> CGKeyCode {
        switch m {
        case .ctrl: 0x3B
        case .shift: 0x38
        case .alt: 0x3A
        case .win: 0x37
        }
    }

    static func flag(_ m: KeyCombo.Modifier) -> CGEventFlags {
        switch m {
        case .ctrl: .maskControl
        case .shift: .maskShift
        case .alt: .maskAlternate
        case .win: .maskCommand
        }
    }

    static func post(_ key: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }

    /// Modifiers down in order, the key, then the modifiers up in reverse.
    static func press(_ p: KeyCombo.Parsed) {
        var flags: CGEventFlags = []
        for m in p.modifiers {
            flags.insert(flag(m))
            post(code(m), down: true, flags: flags)
        }
        post(p.key, down: true, flags: flags)
        post(p.key, down: false, flags: flags)
        for m in p.modifiers.reversed() {
            flags.remove(flag(m))
            post(code(m), down: false, flags: flags)
        }
    }

    /// A media key (NX_KEYTYPE_*), as the keyboard's own play/next/previous keys send it.
    static func media(_ key: Int32) {
        for down in [true, false] {
            let state = down ? 0xA00 : 0xB00
            let e = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: Int((key << 16) | Int32(state)), data2: -1)
            e?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// The phone as a trackpad. A button held for a drag, or ⌘ held for the app
/// switcher, is let go by itself if the phone goes quiet for 10 s.
final class Mouse {
    private var held = false
    private var switching = false
    private var zoom = 0
    private var lastClick = Date.distantPast
    private var clicks = 0
    private var release: Timer?

    private var location: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// `m` has op, dx and dy, already clamped to ±2000.
    func apply(op: String, dx: Int, dy: Int) {
        switch op {
        case "move": move(dx, dy)
        case "scroll":
            // Windows wheel units (120 a notch) to pixels; the Mac's horizontal axis runs the other way.
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                            wheel1: Int32(dy / 3), wheel2: Int32(-dx / 3), wheel3: 0)
            e?.post(tap: .cghidEventTap)
        case "zoom":
            // A pinch: ⌘+ / ⌘− for every notch's worth.
            zoom += dy
            while abs(zoom) >= 120 {
                Keyboard.press(.init(modifiers: [.win], key: zoom > 0 ? 0x18 : 0x1B)) // = and -
                zoom -= zoom > 0 ? 120 : -120
            }
        case "left": click(.left)
        case "right": click(.right)
        case "down":
            button(.leftMouseDown, .left)
            held = true
        case "up": letGoOfButton()
        case "switch":
            guard dx != 0 else { break }
            if !switching {
                Keyboard.post(0x37, down: true, flags: .maskCommand)
                switching = true
            }
            let flags: CGEventFlags = dx < 0 ? [.maskCommand, .maskShift] : .maskCommand
            Keyboard.post(0x30, down: true, flags: flags)
            Keyboard.post(0x30, down: false, flags: flags)
        case "switch_end": endSwitch(cancel: false)
        case "switch_cancel": endSwitch(cancel: true)
        default: break
        }
        release?.invalidate()
        if held || switching {
            release = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.letGo() }
        }
    }

    func letGo() {
        endSwitch(cancel: false)
        letGoOfButton()
    }

    private func move(_ dx: Int, _ dy: Int) {
        let p = clamp(CGPoint(x: location.x + CGFloat(dx), y: location.y + CGFloat(dy)))
        let e = CGEvent(mouseEventSource: nil, mouseType: held ? .leftMouseDragged : .mouseMoved,
                        mouseCursorPosition: p, mouseButton: .left)
        e?.post(tap: .cghidEventTap)
    }

    /// Keeps the pointer on a screen: inside the displays' combined bounds.
    private func clamp(_ p: CGPoint) -> CGPoint {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let rects = ids.map(CGDisplayBounds)
        if rects.contains(where: { $0.contains(p) }) { return p }
        // Off every screen: pull it back onto the nearest one.
        guard let near = rects.min(by: { distance(p, $0) < distance(p, $1) }) else { return p }
        return CGPoint(x: min(max(p.x, near.minX), near.maxX - 1), y: min(max(p.y, near.minY), near.maxY - 1))
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    private func click(_ b: CGMouseButton) {
        // Two quick taps are a double-click, as macOS counts them.
        let now = Date()
        clicks = now.timeIntervalSince(lastClick) < NSEvent.doubleClickInterval ? clicks + 1 : 1
        lastClick = now
        let (down, up): (CGEventType, CGEventType) = b == .left ? (.leftMouseDown, .leftMouseUp) : (.rightMouseDown, .rightMouseUp)
        button(down, b, clicks: b == .left ? clicks : 1)
        button(up, b, clicks: b == .left ? clicks : 1)
    }

    private func button(_ type: CGEventType, _ b: CGMouseButton, clicks: Int = 1) {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: b)
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        e?.post(tap: .cghidEventTap)
    }

    private func letGoOfButton() {
        guard held else { return }
        held = false
        button(.leftMouseUp, .left)
    }

    private func endSwitch(cancel: Bool) {
        guard switching else { return }
        switching = false
        if cancel {
            Keyboard.post(0x35, down: true, flags: .maskCommand)
            Keyboard.post(0x35, down: false, flags: .maskCommand)
        }
        Keyboard.post(0x37, down: false, flags: [])
    }
}
