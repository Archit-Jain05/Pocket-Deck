import DeskCore
import Foundation
import Network
import Security
import SystemConfiguration

/// The phone over Wi-Fi: TLS on 47322, with a certificate made for this Mac.
/// The phone learns the certificate over the cable (in `welcome`) and accepts
/// no other, so nothing else on the network can read the link or stand in
/// for the Mac. Pairing still takes the cable (the hub refuses it here).
final class WifiServer {
    static let port: UInt16 = 47322
    private let hub: Hub
    private var listener: NWListener?
    private var open: [ObjectIdentifier: LineConnection] = [:]
    private var next = 0
    private var cert: Data?

    init(hub: Hub) { self.hub = hub }

    func start() throws {
        let (identity, cert) = try WifiIdentity.load()
        let tls = NWProtocolTLS.Options()
        guard let local = sec_identity_create(identity) else { throw WifiIdentity.Problem("unusable certificate") }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, local)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: Self.port)!)
        listener.newConnectionHandler = { [weak self] conn in self?.serve(conn) }
        listener.stateUpdateHandler = { [weak self] state in
            // Port taken or network gone for good: stop telling phones to look here.
            if case .failed(let error) = state {
                NSLog("PocketDeck: the Wi-Fi link stopped: \(error)")
                self?.listener = nil
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        self.cert = cert
    }

    /// For `welcome`: this Mac's name on the network, its addresses now, the port and the certificate.
    func info() -> Msg? {
        guard let cert, listener != nil else { return nil }
        return ["host": Self.host() ?? "", "addresses": Self.addresses(), "port": Int(Self.port), "cert": cert.base64EncodedString()]
    }

    private func serve(_ conn: NWConnection) {
        next += 1
        let c = LineConnection(id: "wifi-\(next)", conn: conn, hub: hub, overNetwork: true)
        let key = ObjectIdentifier(c)
        open[key] = c
        c.onFinished = { [weak self] in self?.open[key] = nil }
        c.start()
    }

    /// The Mac's Bonjour name, as Name.local.
    static func host() -> String? {
        (SCDynamicStoreCopyLocalHostName(nil) as String?).map { $0 + ".local" }
    }

    /// IPv4 addresses on Wi-Fi and Ethernet (en*), for when the name doesn't resolve.
    static func addresses() -> [String] {
        var out: [String] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            let flags = Int32(i.ifa_flags)
            guard let addr = i.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0,
                  String(cString: i.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if !ip.hasPrefix("169.254.") && !out.contains(ip) { out.append(ip) } // self-assigned: no network there
        }
        return out
    }
}

/// This Mac's certificate for the Wi-Fi link: made once with the system's
/// openssl, kept as a PKCS#12 file beside the pairings (only you can read it),
/// and loaded into memory, not the keychain.
enum WifiIdentity {
    struct Problem: Error, CustomStringConvertible {
        let description: String
        init(_ d: String) { description = d }
    }

    static let file = AppDelegate.folder.appendingPathComponent("wifi-identity.p12")
    private static let pass = "pocketdeck" // the file's permissions guard it, as they do the pairings

    static func load() throws -> (SecIdentity, Data) {
        if !FileManager.default.fileExists(atPath: file.path) { try make() }
        let data = try Data(contentsOf: file)
        var options: [String: Any] = [kSecImportExportPassphrase as String: pass]
        if #available(macOS 15, *) { options[kSecImportToMemoryOnly as String] = true }
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess, let found = (items as? [[String: Any]])?.first,
              let any = found[kSecImportItemIdentity as String] else { throw Problem("can't read \(file.lastPathComponent) (\(status))") }
        let identity = any as! SecIdentity
        var cert: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert else { throw Problem("no certificate in the identity") }
        return (identity, SecCertificateCopyData(cert) as Data)
    }

    private static func make() throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("pocketdeck-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let key = work.appendingPathComponent("key.pem").path, cert = work.appendingPathComponent("cert.pem").path
        try openssl(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert, "-days", "3650", "-subj", "/CN=PocketDeck on \(Host.current().localizedName ?? "Mac")"])
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try openssl(["pkcs12", "-export", "-inkey", key, "-in", cert, "-out", file.path, "-passout", "pass:\(pass)", "-name", "PocketDeck"])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private static func openssl(_ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem("openssl \(args[0]) failed") }
    }
}
