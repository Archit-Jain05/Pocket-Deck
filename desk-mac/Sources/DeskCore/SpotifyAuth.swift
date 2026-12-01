import CryptoKit
import Foundation

/// Signing in to Spotify's Web API (Authorization Code with PKCE: no client
/// secret), for Liked Songs. The browser comes back to a loopback address
/// whose port is picked at sign-in; it's registered without one, as Spotify
/// allows for 127.0.0.1.
public enum SpotifyAuth {
    public static let scopes = "user-library-read user-library-modify"
    public static let registeredRedirect = "http://127.0.0.1/callback"

    /// A Client ID from Spotify's developer dashboard: 32 hex characters.
    public static func isClientId(_ s: String) -> Bool {
        s.count == 32 && s.allSatisfy(\.isHexDigit)
    }

    /// 64 random characters from the ones PKCE allows.
    public static func randomVerifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var rng = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in chars[Int(rng.next(upperBound: UInt64(chars.count)))] })
    }

    /// base64url (no padding) of the verifier's SHA-256.
    public static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func redirect(port: UInt16) -> String { "http://127.0.0.1:\(port)/callback" }

    public static func authorizeURL(clientId: String, redirect: String, state: String, challenge: String) -> URL {
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "scope", value: scopes), URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "state", value: state), URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
        ]
        return c.url!
    }

    public enum Callback: Equatable {
        case code(String)
        case refused(String) // what Spotify said, e.g. access_denied
        case other // not the sign-in coming back (a favicon, someone else's request)
    }

    /// The browser's first request line, e.g. "GET /callback?code=…&state=… HTTP/1.1".
    /// Only a request carrying the state this sign-in sent counts.
    public static func callback(_ requestLine: String, state: String) -> Callback {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET", let c = URLComponents(string: String(parts[1])), c.path == "/callback" else { return .other }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard q["state"] == state else { return .other }
        if let error = q["error"] { return .refused(error) }
        if let code = q["code"], !code.isEmpty { return .code(code) }
        return .other
    }

    /// An application/x-www-form-urlencoded body.
    public static func form(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
    }

    /// Only tracks are liked through the library (Spotify's AppleScript gives the URI).
    public static func isTrack(_ uri: String) -> Bool {
        let id = uri.dropFirst("spotify:track:".count)
        return uri.hasPrefix("spotify:track:") && id.count == 22 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
}
