import Foundation

/// The only keys a phone can press: modifiers, then one key from a fixed list,
/// as macOS virtual key codes. `win` is ⌘, `alt` is ⌥, `ctrl` is ⌃.
public enum KeyCombo {
    public enum Modifier: String, CaseIterable { case ctrl, shift, alt, win }

    public struct Parsed: Equatable {
        public let modifiers: [Modifier]
        public let key: UInt16

        public init(modifiers: [Modifier], key: UInt16) {
            self.modifiers = modifiers
            self.key = key
        }
    }

    static let keys: [String: UInt16] = {
        var k: [String: UInt16] = [
            "enter": 0x24, "esc": 0x35, "tab": 0x30, "space": 0x31, "backspace": 0x33,
            "delete": 0x75, "insert": 0x72, "home": 0x73, "end": 0x77, "pgup": 0x74, "pgdn": 0x79,
            "up": 0x7E, "down": 0x7D, "left": 0x7B, "right": 0x7C,
            "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
            "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
            "t": 0x11, "o": 0x1F, "u": 0x20, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "k": 0x28,
            "n": 0x2D, "m": 0x2E,
            "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A, "8": 0x1C,
            "9": 0x19, "0": 0x1D,
        ]
        let f: [UInt16] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F,
                           0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A] // F1–F20; the Mac has no F21–F24
        for (i, code) in f.enumerated() { k["f\(i + 1)"] = code }
        return k
    }()

    /// Throws ProtocolError for anything that isn't a valid shortcut.
    public static func parse(_ combo: String) throws -> Parsed {
        let tokens = combo.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var mods: [Modifier] = []
        for t in tokens.dropLast() {
            guard let m = Modifier(rawValue: t), !mods.contains(m) else { throw ProtocolError("Not a valid shortcut: \(combo)") }
            mods.append(m)
        }
        guard let last = tokens.last else { throw ProtocolError("Not a valid shortcut: \(combo)") }
        // Print Screen is the Mac's own screenshot: ⌘⇧3.
        if last == "printscreen" {
            for m in [Modifier.win, .shift] where !mods.contains(m) { mods.append(m) }
            return Parsed(modifiers: mods, key: 0x14)
        }
        guard let key = keys[last] else { throw ProtocolError("Not a valid shortcut: \(combo)") }
        return Parsed(modifiers: mods, key: key)
    }

    /// The NX_KEYTYPE_* code of a media key.
    public static func mediaKey(_ op: String) throws -> Int32 {
        switch op {
        case "playpause": return 16
        case "next": return 17
        case "prev": return 18
        default: throw ProtocolError("Unknown media op: \(op)")
        }
    }
}
