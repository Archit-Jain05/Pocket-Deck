import CryptoKit
import Foundation

/// Paired devices, kept as [{device, sha256}] in a JSON file (the same shape
/// as Desk on Windows). Pairing is only possible while opened from the menu
/// bar: 120 s, one device, five tries.
public final class PairingStore {
    public static let codeLife: TimeInterval = 120
    public static let maxTries = 5

    struct Entry: Codable { var device: String; var sha256: String }

    private let path: URL
    private let now: () -> Date
    private var entries: [Entry]
    private var code: String?
    private var openedAt = Date.distantPast
    private var misses = 0

    public init(path: URL, now: @escaping () -> Date = Date.init) {
        self.path = path
        self.now = now
        self.entries = Self.load(path)
    }

    /// Opens pairing and returns the new 6-digit code.
    public func open() -> String {
        let c = String(format: "%06d", Int.random(in: 0..<1_000_000))
        code = c
        openedAt = now()
        misses = 0
        return c
    }

    public var isOpen: Bool { code != nil && now().timeIntervalSince(openedAt) < Self.codeLife }

    /// Until the code stops working; zero once pairing is closed.
    public var timeLeft: TimeInterval { isOpen ? Self.codeLife - now().timeIntervalSince(openedAt) : 0 }

    public func close() { code = nil }

    /// The new token, or nil. Always nil while pairing is closed.
    public func tryPair(code given: String, device: String) -> String? {
        guard isOpen, let code else { return nil }
        guard Self.same(Array(given.utf8), Array(code.utf8)) else {
            misses += 1
            if misses >= Self.maxTries { self.code = nil }
            return nil
        }
        self.code = nil
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        entries.append(Entry(device: device, sha256: Self.hash(token)))
        save()
        return token
    }

    public func isKnown(_ token: String) -> Bool {
        let h = Array(Self.hash(token).utf8)
        return entries.contains { Self.same(Array($0.sha256.utf8), h) }
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Compares in constant time for equal lengths.
    static func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in a.indices { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    static func load(_ path: URL) -> [Entry] {
        guard let data = try? Data(contentsOf: path) else { return [] }
        if let entries = try? JSONDecoder().decode([Entry].self, from: data) { return entries }
        // Damaged: start with no pairings (devices pair again), and keep it aside.
        let aside = path.appendingPathExtension("damaged")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: path, to: aside)
        return []
    }

    private func save() {
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(entries) { try? data.write(to: path, options: .atomic) }
    }
}
