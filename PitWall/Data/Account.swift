import CryptoKit
import Foundation
import Observation
import Security

// The F1 TV sign-in. F1's timing archive and live feed take the F1 TV "subscription token" (a JWT)
// as a Bearer header, the way FastF1 sends it. Pit Wall gets one by signing in to F1 itself (OAuth2
// authorization code + PKCE against F1's identity service, PingOne at id.formula1.com, driven
// through its JSON flow API) and keeps only that token, in the Keychain. The password goes only to
// id.formula1.com and is never kept. A port of src/sessions/f1login.ts and f1account.ts.

struct LoginError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
@Observable
final class F1Account {
    /// The F1 TV subscription token (a JWT), sent as a Bearer header to the live feed and archive
    private(set) var token: String?
    private(set) var email: String?
    private(set) var expires: Date?
    /// "F1 TV Pro", "F1 TV Access"
    private(set) var product: String?
    /// Why the last token can't be used ("expired", "refused"), shown next to the sign-in
    private(set) var problem: String?
    /// A sign-in is in progress
    private(set) var signingIn = false

    var isSignedIn: Bool { validToken != nil }

    /// The token if it hasn't run out
    var validToken: String? {
        guard let token else { return nil }
        if let expires, expires <= Date() { return nil }
        return token
    }

    private static let keychainService = "com.marcuslai.PitWall"
    private static let keychainAccount = "f1tv-token"
    private static let emailKey = "f1tv.email"

    /// Without the `keychain`, signed out: the tools that check the app (Tests, Renders) never read
    /// the sign-in
    init(keychain: Bool = true) {
        if keychain, let t = Keychain.read(service: Self.keychainService, account: Self.keychainAccount) {
            use(t)
            email = UserDefaults.standard.string(forKey: Self.emailKey)
            if let expires, expires <= Date() { problem = "Your F1 TV sign-in has expired" }
        }
    }

    private func use(_ t: String) {
        let c = JWT.claims(t)
        token = t
        expires = (c?["exp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        product = c?["SubscribedProduct"] as? String
        problem = nil
    }

    /// Signs in with an F1 account's email and password. Sent once only: a resend after a wrong
    /// password could lock the account.
    func signIn(email: String, password: String) async throws {
        signingIn = true
        defer { signingIn = false }
        let t = try await LoginFlow.signIn(username: email, password: password)
        if let c = JWT.claims(t), (c["SubscriptionStatus"] as? String)?.lowercased() == "inactive" {
            throw LoginError("Signed in, but this F1 account's F1 TV subscription isn't active")
        }
        // Check F1's timing service takes it before keeping it
        if await LoginFlow.archiveAccepts(t) == false {
            throw LoginError("F1 signed you in, but its timing service refused the F1 TV token it gave out")
        }
        Keychain.write(t, service: Self.keychainService, account: Self.keychainAccount)
        UserDefaults.standard.set(email, forKey: Self.emailKey)
        use(t)
        self.email = email
    }

    func signOut() {
        Keychain.delete(service: Self.keychainService, account: Self.keychainAccount)
        UserDefaults.standard.removeObject(forKey: Self.emailKey)
        token = nil
        email = nil
        expires = nil
        product = nil
        problem = nil
    }

    /// F1 refused this token (401): forget it
    func reportRefused(_ token: String) {
        guard token == self.token else { return }
        signOut()
        problem = "F1 refused your F1 TV sign-in. Sign in again."
    }
}

// MARK: - The sign-in flow

enum LoginFlow {
    static let accountOrigin = "https://account.formula1.com"
    static let idpOrigin = "https://id.formula1.com"
    private static let ping = ["X-Requested-With": "ping-sdk"]

    struct Config {
        var clientId: String
        var policyId: String
    }

    /// One session per sign-in: the identity service ties the steps together with cookies
    private static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpShouldSetCookies = true
        c.httpCookieAcceptPolicy = .always
        return URLSession(configuration: c)
    }

    /// F1's public sign-in settings, read from its account site like FastF1 does
    static func loadConfig(_ session: URLSession) async throws -> Config {
        let (data, res) = try await session.data(from: URL(string: "\(accountOrigin)/scripts/main.min.js")!)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LoginError("Couldn't reach F1's account site (\(status))") }
        let text = String(decoding: data, as: UTF8.self)
        guard let body = firstMatch(#"\bdavinci:\{([^}]*)\}"#, in: text),
              let clientId = firstMatch(#"\bclientId:"([^"]+)""#, in: body),
              let policyId = firstMatch(#"\bacrValues:"([^"]+)""#, in: body)
        else { throw LoginError("F1's sign-in has changed; Pit Wall couldn't find its settings") }
        return Config(clientId: clientId, policyId: policyId)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func random(_ n: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &bytes)
        return base64url(Data(bytes))
    }

    private static func readStep(_ data: Data, _ res: URLResponse) -> [String: Any] {
        var step = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) && step["message"] == nil { step["message"] = "F1's sign-in answered \(status)" }
        return step
    }

    /// The whole flow: authorize → send the credentials → swap the code for the F1 TV token
    static func signIn(username: String, password: String) async throws -> String {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let cfg = try await loadConfig(session)
        let verifier = random(48)
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = random(16)

        var authorize = URLComponents(string: "\(idpOrigin)/as/authorize")!
        authorize.queryItems = [
            .init(name: "client_id", value: cfg.clientId),
            .init(name: "response_type", value: "code"),
            .init(name: "response_mode", value: "pi.flow"),
            .init(name: "scope", value: "openid"),
            .init(name: "state", value: state),
            .init(name: "nonce", value: random(16)),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "acr_values", value: cfg.policyId),
        ]
        var req = URLRequest(url: authorize.url!)
        for (k, v) in ping { req.setValue(v, forHTTPHeaderField: k) }
        let (d1, r1) = try await session.data(for: req)
        var step = readStep(d1, r1)

        if !done(step) {
            guard let next = ((step["_links"] as? [String: Any])?["next"] as? [String: Any])?["href"] as? String,
                  next.hasPrefix("\(idpOrigin)/"), let nextURL = URL(string: next)
            else {
                throw LoginError((step["message"] as? String).map { "F1 said: \($0)" } ?? "F1's sign-in didn't offer a place to send the password")
            }
            var post = URLRequest(url: nextURL)
            post.httpMethod = "POST"
            for (k, v) in ping { post.setValue(v, forHTTPHeaderField: k) }
            post.setValue("application/json", forHTTPHeaderField: "Content-Type")
            post.setValue(step["interactionId"] as? String ?? "", forHTTPHeaderField: "interactionId")
            let body: [String: Any] = [
                "id": step["id"] ?? NSNull(),
                "eventName": step["eventName"] ?? NSNull(),
                "interactionId": step["interactionId"] ?? NSNull(),
                "parameters": ["eventType": "submit", "data": ["actionKey": "SIGNIN", "formData": ["username": username, "password": password]]],
            ]
            post.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (d2, r2) = try await session.data(for: post)
            step = readStep(d2, r2)
            guard step["status"] as? String == "COMPLETED" else {
                let why = ((step["details"] as? [[String: Any]])?.first?["message"] as? String) ?? (step["message"] as? String)
                throw LoginError(why.map { "F1 said: \($0)" } ?? "F1 didn't accept the sign-in")
            }
        }

        let auth = step["authorizeResponse"] as? [String: Any]
        guard let code = auth?["code"] as? String, auth?["state"] as? String == state else {
            throw LoginError("F1's sign-in came back for a different request")
        }
        var tokenReq = URLRequest(url: URL(string: "\(idpOrigin)/as/token")!)
        tokenReq.httpMethod = "POST"
        tokenReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "client_id", value: cfg.clientId),
            .init(name: "code", value: code),
            .init(name: "code_verifier", value: verifier),
        ]
        tokenReq.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (d3, r3) = try await session.data(for: tokenReq)
        let json = (try? JSONSerialization.jsonObject(with: d3)) as? [String: Any] ?? [:]
        let status = (r3 as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), let access = json["access_token"] as? String else {
            throw LoginError(json["error_description"] as? String ?? "F1's sign-in answered \(status)")
        }
        guard let t = JWT.claims(access)?["subscriptionToken"] as? String else {
            throw LoginError("Signed in, but this F1 account has no F1 TV subscription")
        }
        return t
    }

    private static func done(_ step: [String: Any]) -> Bool {
        step["status"] as? String == "COMPLETED" && (step["authorizeResponse"] as? [String: Any])?["code"] is String
    }

    /// Whether F1's archive takes this token: false on a 401, nil when it couldn't say
    static func archiveAccepts(_ token: String) async -> Bool? {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        var req = URLRequest(url: URL(string: "https://livetiming.formula1.com/static/\(year)/Index.json")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (_, res) = try? await Archive.session.data(for: req), let http = res as? HTTPURLResponse else { return nil }
        if http.statusCode == 401 { return false }
        return (200..<300).contains(http.statusCode) ? true : nil
    }
}

enum JWT {
    /// The claims of a JWT, unverified (only read to find the token's expiry and product)
    static func claims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let data = Data(base64Encoded: b64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

// MARK: - Keychain

enum Keychain {
    private static func query(_ service: String, _ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func read(service: String, account: String) -> String? {
        var q = query(service, account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String, service: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let q = query(service, account)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "Pit Wall F1 TV sign-in"
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func delete(service: String, account: String) {
        SecItemDelete(query(service, account) as CFDictionary)
    }
}
