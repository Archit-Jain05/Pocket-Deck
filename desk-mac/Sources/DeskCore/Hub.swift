import Foundation

/// One protocol message: a JSON object with its type in "t".
public typealias Msg = [String: Any]

public enum Protocol {
    public static let version = 1

    /// The message in one line, or nil if it isn't a JSON object with a string "t".
    public static func parse(_ line: String) -> Msg? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)),
              let m = obj as? Msg, m["t"] is String else { return nil }
        return m
    }

    public static func encode(_ m: Msg) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: m, options: [.withoutEscapingSlashes])) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }
}

/// A phone's connection, whatever carries it.
public protocol Connection: AnyObject {
    var id: String { get }
    /// Wireless (Wi-Fi or Bluetooth) rather than the cable or this Mac itself.
    var overNetwork: Bool { get }
    func send(_ m: Msg)
    func close()
}

public extension Connection {
    var overNetwork: Bool { false }
}

public protocol CommandHandler: AnyObject {
    func onCommand(from c: Connection, _ m: Msg)
    func onPaired(_ c: Connection)
}

/// Every connection, whatever the link. Gatekeeps pairing, then hands
/// commands from paired connections to the handler. Call it from one queue
/// only (Desk uses the main queue for everything).
public final class Hub {
    private final class Client { var paired = false; var subscribed = false }

    private let pairing: PairingStore
    private let laptop: String
    private var clients: [ObjectIdentifier: (Connection, Client)] = [:]
    public weak var handler: CommandHandler?
    /// A device just paired with the code (the menu bar closes its code window).
    public var onNewPairing: ((String) -> Void)?
    /// Where this Mac listens on the network and its certificate, for `welcome`; nil when it doesn't.
    public var wifi: (() -> Msg?)?
    /// The Bluetooth service this Mac advertises, for `welcome`; nil when it doesn't.
    public var bluetooth: (() -> Msg?)?

    public init(pairing: PairingStore, laptop: String) {
        self.pairing = pairing
        self.laptop = laptop
    }

    /// Still connected (a closed one is forgotten).
    public func isOpen(_ c: Connection) -> Bool { clients[ObjectIdentifier(c)] != nil }

    public var subscribers: Int { clients.values.filter { $0.1.paired && $0.1.subscribed }.count }
    public var connected: Int { clients.values.filter { $0.1.paired }.count }
    public var connectedOverNetwork: Int { connected(where: { $0.overNetwork }) }
    /// Paired connections that match, for the menu's "over Wi-Fi" and "over Bluetooth".
    public func connected(where match: (Connection) -> Bool) -> Int { clients.values.filter { $0.1.paired && match($0.0) }.count }

    public func onLine(_ c: Connection, _ line: String) {
        guard let m = Protocol.parse(line), let t = m["t"] as? String else { return }
        let key = ObjectIdentifier(c)
        let client = clients[key]?.1 ?? Client()
        clients[key] = (c, client)

        if !client.paired {
            switch t {
            case "hello":
                guard (m["v"] as? Int) == Protocol.version else { return c.send(["t": "denied", "reason": "version"]) }
                if let token = m["token"] as? String, pairing.isKnown(token) {
                    accept(c, client, token)
                } else {
                    c.send(["t": "denied", "reason": m["token"] is String ? "token" : "pair"])
                }
            case "pair":
                // Only over the cable: a code can't be guessed at from across the network.
                if !c.overNetwork, let code = m["code"] as? String, let device = m["device"] as? String,
                   let token = pairing.tryPair(code: code, device: device) {
                    accept(c, client, token)
                    onNewPairing?(device)
                } else {
                    c.send(["t": "denied", "reason": "pair"])
                }
            default:
                break // nothing else is read before pairing
            }
            return
        }

        switch t {
        case "stats_sub": client.subscribed = (m["on"] as? Bool) ?? false
        case "hello", "pair": break
        default: handler?.onCommand(from: c, m)
        }
    }

    private func accept(_ c: Connection, _ client: Client, _ token: String) {
        client.paired = true
        var welcome: Msg = ["t": "welcome", "v": Protocol.version, "laptop": laptop, "token": token]
        if let wifi = wifi?() { welcome["wifi"] = wifi }
        if let bluetooth = bluetooth?() { welcome["bluetooth"] = bluetooth }
        c.send(welcome)
        handler?.onPaired(c)
    }

    public func onClosed(_ c: Connection) {
        clients[ObjectIdentifier(c)] = nil
    }

    /// Sends to every paired connection.
    public func broadcast(_ m: Msg) {
        for (c, client) in clients.values where client.paired { c.send(m) }
    }

    /// To the paired phones that asked for stats.
    public func toSubscribers(_ m: Msg) {
        for (c, client) in clients.values where client.paired && client.subscribed { c.send(m) }
    }
}
