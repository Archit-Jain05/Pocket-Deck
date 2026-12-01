import AppKit
import DeskCore
import Network
import Security

/// Spotify's Liked Songs, through its Web API: the Spotify app doesn't tell
/// other programs. Needs connecting once (menu bar → Connect Spotify): a
/// Client ID from the person's own Spotify developer app, then signing in in
/// the browser. The refresh token is kept in the Keychain. Main queue only.
final class SpotifyLikes {
    private static let clientIdKey = "spotifyClientId"

    private var clientId: String? {
        get { UserDefaults.standard.string(forKey: Self.clientIdKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.clientIdKey) }
    }
    private var access: (token: String, until: Date)?
    private var waiting: [(String?) -> Void]? // callers waiting on a token refresh
    private var known: [String: Bool] = [:] // track URI → liked
    private var checkedAt: [String: Date] = [:]
    private var checking = Set<String>()
    private var listener: NWListener?

    var connected: Bool { clientId != nil && Keychain.get("refresh") != nil }

    /// Whether the track is liked, as far as known; asks Spotify in the
    /// background when it's new or was asked 30 s ago, then calls `changed`.
    func liked(_ uri: String, changed: @escaping () -> Void) -> Bool? {
        guard connected, SpotifyAuth.isTrack(uri) else { return nil }
        if !checking.contains(uri), Date().timeIntervalSince(checkedAt[uri] ?? .distantPast) >= 30 {
            checking.insert(uri)
            request("GET", "me/library/contains?uris=\(uri)") { data, status in
                self.checking.remove(uri)
                self.checkedAt[uri] = Date()
                guard status == 200, let data, let answer = (try? JSONSerialization.jsonObject(with: data)) as? [Bool],
                      let liked = answer.first, self.known[uri] != liked else { return }
                self.known[uri] = liked
                changed()
            }
        }
        return known[uri]
    }

    /// Adds the track to Liked Songs, or takes it out. `done` gets nil, or what went wrong.
    func set(_ uri: String, liked: Bool, done: @escaping (String?) -> Void) {
        guard connected, SpotifyAuth.isTrack(uri) else { return done("Connect Spotify in PocketDeck's menu on the Mac first.") }
        request(liked ? "PUT" : "DELETE", "me/library?uris=\(uri)") { _, status in
            switch status {
            case 200..<300:
                self.known[uri] = liked
                self.checkedAt[uri] = Date()
                done(nil)
            case 403: done("Spotify refused: your account needs to be on the app's Users Management list, with Premium.")
            case 429: done("Spotify says too many requests: try again in a minute.")
            default: done("Spotify didn't take that.")
            }
        }
    }

    func disconnect() {
        Keychain.set("refresh", nil)
        access = nil
        known = [:]
        checkedAt = [:]
    }

    // MARK: Connecting

    /// Asks for the Client ID (explaining where it comes from), then signs in in the browser.
    func connect() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Connect Spotify for likes"
        alert.informativeText = """
            Spotify only shares Liked Songs with apps you register yourself (the account needs Premium). Once:

            1. Open the Spotify dashboard and create an app.
            2. Redirect URI: \(SpotifyAuth.registeredRedirect)
            3. Under "Which API/SDKs", tick Web API, then save.
            4. Copy the app's Client ID here.
            """
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "Client ID"
        field.stringValue = clientId ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Open the Spotify dashboard")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let id = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard SpotifyAuth.isClientId(id) else { return say("That isn't a Client ID", "It's 32 letters and digits, on your app's page in the Spotify dashboard.") }
            clientId = id
            signIn(id)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!)
            DispatchQueue.main.async { self.connect() }
        default:
            break
        }
    }

    /// Listens on a loopback port for the browser to come back, then opens Spotify's sign-in.
    private func signIn(_ id: String) {
        listener?.cancel()
        let verifier = SpotifyAuth.randomVerifier(), state = UUID().uuidString
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let l = try? NWListener(using: params) else { return say("Couldn't connect Spotify", "PocketDeck couldn't listen for the sign-in.") }
        listener = l
        l.newConnectionHandler = { [weak self] conn in
            conn.start(queue: .main)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { data, _, _, _ in
                guard let self else { return conn.cancel() }
                let line = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
                let result = SpotifyAuth.callback(line, state: state)
                let page: String
                switch result {
                case .code: page = "PocketDeck is connected to Spotify. You can close this tab."
                case .refused: page = "Spotify wasn't connected. You can close this tab."
                case .other: page = ""
                }
                let body = page.isEmpty ? "" : "<!doctype html><meta charset=utf-8><title>PocketDeck</title><p style=\"font:16px -apple-system;margin:40px\">\(page)</p>"
                let reply = "HTTP/1.1 \(page.isEmpty ? "404 Not Found" : "200 OK")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                conn.send(content: Data(reply.utf8), completion: .contentProcessed { _ in conn.cancel() })
                switch result {
                case .code(let code):
                    self.listener?.cancel()
                    self.listener = nil
                    let redirect = SpotifyAuth.redirect(port: l.port?.rawValue ?? 0)
                    self.tokenRequest([("grant_type", "authorization_code"), ("code", code), ("redirect_uri", redirect),
                                       ("client_id", id), ("code_verifier", verifier)]) { ok in
                        if ok { self.say("Spotify is connected", "The heart on the phone's Now playing page now likes songs in Spotify.") }
                        else { self.say("Couldn't connect Spotify", "Check the Client ID, and that the app's Redirect URI is \(SpotifyAuth.registeredRedirect).") }
                    }
                case .refused:
                    self.listener?.cancel()
                    self.listener = nil
                case .other:
                    break
                }
            }
        }
        l.stateUpdateHandler = { [weak self] s in
            guard case .ready = s, let port = l.port?.rawValue else { return }
            NSWorkspace.shared.open(SpotifyAuth.authorizeURL(clientId: id, redirect: SpotifyAuth.redirect(port: port),
                                                             state: state, challenge: SpotifyAuth.challenge(verifier)))
            // Given up on after 5 minutes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 300) { if self?.listener === l { l.cancel(); self?.listener = nil } }
        }
        l.start(queue: .main)
    }

    private func say(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    // MARK: Tokens and requests

    /// An access token, refreshed when it's within a minute of running out.
    private func token(_ done: @escaping (String?) -> Void) {
        if let a = access, a.until > Date().addingTimeInterval(60) { return done(a.token) }
        guard let clientId, let refresh = Keychain.get("refresh") else { return done(nil) }
        if waiting != nil { waiting?.append(done); return }
        waiting = [done]
        tokenRequest([("grant_type", "refresh_token"), ("refresh_token", refresh), ("client_id", clientId)]) { ok in
            let token = ok ? self.access?.token : nil
            let callers = self.waiting ?? []
            self.waiting = nil
            callers.forEach { $0(token) }
        }
    }

    /// Spotify may hand back a new refresh token, which replaces the old one;
    /// a refused one means signing in again.
    private func tokenRequest(_ form: [(String, String)], done: @escaping (Bool) -> Void) {
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = SpotifyAuth.form(form)
        URLSession.shared.dataTask(with: r) { data, _, _ in
            let reply = data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
            DispatchQueue.main.async {
                if let token = reply["access_token"] as? String {
                    self.access = (token, Date().addingTimeInterval(TimeInterval(reply["expires_in"] as? Int ?? 3600)))
                    if let refresh = reply["refresh_token"] as? String { Keychain.set("refresh", refresh) }
                    done(true)
                } else {
                    if reply["error"] as? String == "invalid_grant" { self.disconnect() }
                    done(false)
                }
            }
        }.resume()
    }

    /// A Web API call; one retry with a fresh token if the old one was turned down.
    private func request(_ method: String, _ path: String, retried: Bool = false, done: @escaping (Data?, Int) -> Void) {
        token { token in
            guard let token, let url = URL(string: "https://api.spotify.com/v1/" + path) else { return done(nil, 401) }
            var r = URLRequest(url: url)
            r.httpMethod = method
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: r) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async {
                    if status == 401 && !retried {
                        self.access = nil
                        return self.request(method, path, retried: true, done: done)
                    }
                    done(data, status)
                }
            }.resume()
        }
    }
}

/// PocketDeck's own Keychain items (generic passwords).
enum Keychain {
    static let service = "in.architjain.pocketdeck.spotify"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// nil removes it.
    static func set(_ account: String, _ value: String?) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard let value else { return }
        var add = query
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
