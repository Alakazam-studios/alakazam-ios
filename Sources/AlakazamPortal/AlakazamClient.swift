import Foundation

/// Client for the Alakazam programmable-worlds REST API (https://api.alakazam.gg/v1).
/// Create + manage worlds and characters, drive talk-to characters (say / tts / image),
/// and mint runtime session tokens. A thin async/await wrapper — every method is one endpoint.
///
/// Two credential kinds (the two-token rule):
///  • A SECRET key (`sk_…`) creates/edits worlds and mints session tokens. SERVER / PROTOTYPE
///    ONLY — never ship it in an app. Pass it, or leave `nil` to read `AlakazamAuth.getApiKey()`.
///  • A SESSION TOKEN (short-lived, minted by your backend via ``mintSession(worldId:playerIdentity:origin:ttlSeconds:)``)
///    authorizes the runtime character turns from the client. Pass it to the `character*` calls.
///
/// Start with an `sk_test_…` key — it runs a free, mocked sandbox (responses carry `mock: true`).
/// Docs: https://docs.alakazam.gg
///
/// Immutable + thread-safe (`Sendable`): all stored state is `let` and `URLSession` is thread-safe.
public final class AlakazamClient: Sendable {
    /// Default API base — `https://api.alakazam.gg`.
    public static let defaultBaseUrl = AlakazamAuth.defaultBaseUrl

    private let baseUrl: String
    private let secretKey: String?
    private let urlSession: URLSession

    /// - Parameters:
    ///   - secretKey: Your `sk_` key. If `nil`/empty, `AlakazamAuth.getApiKey()` is used.
    ///   - baseUrl: API base. Defaults to `https://api.alakazam.gg`.
    ///   - urlSession: The `URLSession` to use (defaults to `.shared`).
    public init(secretKey: String? = nil, baseUrl: String? = nil, urlSession: URLSession = .shared) {
        let key = (secretKey?.isEmpty == false) ? secretKey : AlakazamAuth.getApiKey()
        self.secretKey = (key?.isEmpty == false) ? key : nil
        let b = (baseUrl?.isEmpty == false) ? baseUrl! : Self.defaultBaseUrl
        self.baseUrl = b.hasSuffix("/") ? String(b.dropLast()) : b
        self.urlSession = urlSession
    }

    /// Whether a secret key is available (prototype mode) — i.e. this client can mint session
    /// tokens itself. `false` in a shipped app, which must be handed a backend-minted token.
    public var hasSecretKey: Bool { secretKey != nil }

    // ── Worlds (secret key) ─────────────────────────────────────────────────

    /// Generate a world from a premise and/or a seed image (URL or base64). Returns worldId, slug, cover.
    /// Optional fields are omitted from the body when empty (never sent as `""`), matching the Unity/Unreal ports.
    public func createWorld(premise: String,
                            name: String? = nil,
                            frameUrl: String? = nil,
                            frameB64: String? = nil,
                            pov: String? = nil) async throws -> WorldResult {
        var body = JSONBody()
        // premise is conditionally-required (a frame alone is enough), so it is omitted when
        // empty too — byte-identical to the other ports' field order.
        body.set("premise", premise)
        body.set("name", name)
        body.set("frame_url", frameUrl)
        body.set("frame_b64", frameB64)
        body.set("pov", pov)
        let data = try await send("POST", "/v1/worlds", body: body.build(), secret: secretKey)
        return try decode(WorldResult.self, data)
    }

    /// Import a pre-compiled SMWorld verbatim (no recompile). Pass the world graph as a raw JSON
    /// object string; it is persisted under the `world` field. Returns worldId, slug, imported.
    public func importWorld(worldJson: String,
                            name: String? = nil,
                            description: String? = nil) async throws -> WorldResult {
        var body = JSONBody()
        body.setRaw("world", worldJson)
        body.set("name", name)
        body.set("description", description)
        let data = try await send("POST", "/v1/worlds", body: body.build(), secret: secretKey)
        return try decode(WorldResult.self, data)
    }

    /// Fetch one world by id. The compiled graph is nested under `world`.
    public func getWorld(_ id: String) async throws -> JSONValue {
        let data = try await send("GET", "/v1/worlds/\(Self.urlEncode(id))", body: nil, secret: secretKey)
        return try decode(JSONValue.self, data)
    }

    /// List your app's worlds (`{ worlds, nextCursor }`). Pass the prior nextCursor to page.
    public func listWorlds(limit: Int = 20, cursor: String? = nil) async throws -> JSONValue {
        var path = "/v1/worlds?limit=\(limit)"
        if let cursor = cursor, !cursor.isEmpty { path += "&cursor=" + Self.urlEncode(cursor) }
        let data = try await send("GET", path, body: nil, secret: secretKey)
        return try decode(JSONValue.self, data)
    }

    /// Fork a world (yours or a public one) into a new private world.
    public func forkWorld(_ id: String) async throws -> ForkResult {
        let data = try await send("POST", "/v1/worlds/\(Self.urlEncode(id))/forks", body: "{}", secret: secretKey)
        return try decode(ForkResult.self, data)
    }

    /// Edit a world's graph in natural language. Returns the updated world + diagnostics + reply (raw JSON).
    public func editWorld(_ id: String, instruction: String) async throws -> JSONValue {
        let body = "{\"instruction\":\(Self.jsonString(instruction))}"
        let data = try await send("POST", "/v1/worlds/\(Self.urlEncode(id))/edit", body: body, secret: secretKey)
        return try decode(JSONValue.self, data)
    }

    /// Like a public world (increments its like counter). A publishable `pk_` key is enough.
    public func likeWorld(_ id: String) async throws {
        _ = try await send("POST", "/v1/worlds/\(Self.urlEncode(id))/like", body: "{}", secret: secretKey)
    }

    // ── Characters (secret key to create; session token to talk) ────────────

    /// Create a talk-to character. Authored: (name, premise|frame, authored: true). Returns id, slug.
    /// premise / frameB64 are omitted from the body when empty (never sent as `""`).
    public func createCharacter(name: String,
                                premise: String,
                                authored: Bool = true,
                                frameB64: String? = nil) async throws -> CharacterResult {
        var body = JSONBody()
        body.set("name", name)
        body.set("premise", premise)
        body.set("frame_b64", frameB64)
        body.setBool("authored", authored)
        let data = try await send("POST", "/v1/characters", body: body.build(), secret: secretKey)
        return try decode(CharacterResult.self, data)
    }

    /// List your app's characters (`{ characters, nextCursor }`). Pass the prior nextCursor to page.
    public func listCharacters(limit: Int = 20, cursor: String? = nil) async throws -> JSONValue {
        var path = "/v1/characters?limit=\(limit)"
        if let cursor = cursor, !cursor.isEmpty { path += "&cursor=" + Self.urlEncode(cursor) }
        let data = try await send("GET", path, body: nil, secret: secretKey)
        return try decode(JSONValue.self, data)
    }

    // ── Sessions / embed (secret key mints; runtime uses the token) ─────────

    /// Mint a short-lived session token for a world (the two-token rule). Do this on your backend
    /// in production; the token authorizes the runtime character/embed calls. `ttlSeconds` is clamped
    /// server-side to 60–3600 (default 300); pass 0 to omit it and take the server default.
    public func mintSession(worldId: String,
                            playerIdentity: String? = nil,
                            origin: String? = nil,
                            ttlSeconds: Int = 0) async throws -> SessionToken {
        var body = JSONBody()
        body.setRequired("worldId", worldId)
        body.set("playerIdentity", playerIdentity)
        body.set("origin", origin)
        if ttlSeconds > 0 { body.setInt("ttlSeconds", ttlSeconds) }
        let data = try await send("POST", "/v1/sessions/token", body: body.build(), secret: secretKey)
        return try decode(SessionToken.self, data)
    }

    /// Open a play session for a minted token → `{ worldId, reactorJwt, expiresIn, world }`.
    public func connectSession(_ sessionToken: String) async throws -> ConnectResult {
        let body = "{\"token\":\(Self.jsonString(sessionToken))}"
        let data = try await send("POST", "/v1/sessions/connect", body: body, secret: nil, sessionToken: sessionToken)
        return try decode(ConnectResult.self, data)
    }

    /// Refresh the runtime JWT for a live session → `{ reactorJwt, expiresIn, expiresAt }`.
    public func refreshSession(_ sessionToken: String) async throws -> RefreshResult {
        let body = "{\"token\":\(Self.jsonString(sessionToken))}"
        let data = try await send("POST", "/v1/sessions/refresh", body: body, secret: nil, sessionToken: sessionToken)
        return try decode(RefreshResult.self, data)
    }

    /// Bind the runtime session id to this session (for kill / attribution). Returns 204.
    public func trackSession(_ sessionToken: String, reactorSessionId: String) async throws {
        let body = "{\"token\":\(Self.jsonString(sessionToken)),\"reactorSessionId\":\(Self.jsonString(reactorSessionId))}"
        _ = try await send("POST", "/v1/sessions/track", body: body, secret: nil, sessionToken: sessionToken)
    }

    /// End the session (stops billing) → `{ ok, seconds }`.
    public func endSession(_ sessionToken: String) async throws -> EndResult {
        let body = "{\"token\":\(Self.jsonString(sessionToken))}"
        let data = try await send("POST", "/v1/sessions/end", body: body, secret: nil, sessionToken: sessionToken)
        return try decode(EndResult.self, data)
    }

    // ── Runtime character turns (SESSION TOKEN auth) ────────────────────────

    /// One character turn: send what the player said, get the reply + stance.
    public func characterSay(_ characterId: String, sessionToken: String, text: String) async throws -> SayResult {
        let body = "{\"token\":\(Self.jsonString(sessionToken)),\"text\":\(Self.jsonString(text))}"
        let data = try await send("POST", "/v1/characters/\(Self.urlEncode(characterId))/say", body: body, secret: nil, sessionToken: sessionToken)
        return try decode(SayResult.self, data)
    }

    /// Synthesize the character's voice for a line. Returns raw audio/mpeg (MP3) bytes.
    public func characterTts(_ characterId: String, sessionToken: String, text: String) async throws -> Data {
        let body = "{\"token\":\(Self.jsonString(sessionToken)),\"text\":\(Self.jsonString(text))}"
        return try await send("POST", "/v1/characters/\(Self.urlEncode(characterId))/tts", body: body, secret: nil, sessionToken: sessionToken)
    }

    /// Paint a `show_image` picture for the character. Returns `{ src, generated }`.
    /// `prompt` is optional — omitted from the body when empty (never sent as `""`).
    public func characterImage(_ characterId: String, sessionToken: String, prompt: String? = nil) async throws -> ImageResult {
        var body = JSONBody()
        body.setRequired("token", sessionToken)
        body.set("prompt", prompt)
        let data = try await send("POST", "/v1/characters/\(Self.urlEncode(characterId))/image", body: body.build(), secret: nil, sessionToken: sessionToken)
        return try decode(ImageResult.self, data)
    }

    // ── Usage ────────────────────────────────────────────────────────────────

    /// Today's usage vs your daily caps.
    public func getUsage() async throws -> UsageSnapshot {
        let data = try await send("GET", "/v1/usage", body: nil, secret: secretKey)
        return try decode(UsageSnapshot.self, data)
    }

    /// The durable, token-free public play page for a PUBLIC world's slug.
    public static func publicPlayUrl(_ slug: String) -> String {
        "https://play.alakazam.gg/?play=\(urlEncode(slug))"
    }

    // ── transport ────────────────────────────────────────────────────────────

    private func send(_ method: String,
                      _ path: String,
                      body: String?,
                      secret: String?,
                      sessionToken: String? = nil) async throws -> Data {
        guard let url = URL(string: baseUrl + path) else { throw AlakazamError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let body = body, !body.isEmpty {
            req.httpBody = Data(body.utf8)
        }
        // Session token takes precedence over the secret key when present.
        let bearer = (sessionToken?.isEmpty == false) ? sessionToken : secret
        if let bearer = bearer, !bearer.isEmpty {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: req)
        } catch {
            throw AlakazamError.transport(error)
        }
        guard let http = response as? HTTPURLResponse else { throw AlakazamError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = data.isEmpty ? nil : String(data: data, encoding: .utf8)
            throw AlakazamError.from(status: http.statusCode, detail: detail)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AlakazamError.decoding(error)
        }
    }

    // ── JSON helpers ───────────────────────────────────────────────────────

    /// Percent-encode a path/query component the way the other ports do (RFC 3986 unreserved set).
    static func urlEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Minimal JSON string escaper — mirrors the Unity/Unreal ports so hand-built bodies are byte-identical.
    static func jsonString(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
        return out
    }
}

/// Builds a JSON object body with the same comma-management + optional-omission rules as the
/// Unity/Unreal ports: `set` omits empty optionals (never sends `""`); `setRequired` always emits.
struct JSONBody {
    private var parts: [String] = []

    /// Emit `"key": value` only when `value` is non-empty (optional-omission rule).
    mutating func set(_ key: String, _ value: String?) {
        guard let value = value, !value.isEmpty else { return }
        parts.append("\(AlakazamClient.jsonString(key)):\(AlakazamClient.jsonString(value))")
    }

    /// Always emit `"key": value` (for required string fields, matching the ports).
    mutating func setRequired(_ key: String, _ value: String) {
        parts.append("\(AlakazamClient.jsonString(key)):\(AlakazamClient.jsonString(value))")
    }

    /// Always emit `"key": <rawJson>` verbatim (e.g. an already-serialized world graph).
    mutating func setRaw(_ key: String, _ rawJson: String) {
        parts.append("\(AlakazamClient.jsonString(key)):\(rawJson)")
    }

    /// Always emit `"key": <int>`.
    mutating func setInt(_ key: String, _ value: Int) {
        parts.append("\(AlakazamClient.jsonString(key)):\(value)")
    }

    /// Always emit `"key": true|false`.
    mutating func setBool(_ key: String, _ value: Bool) {
        parts.append("\(AlakazamClient.jsonString(key)):\(value ? "true" : "false")")
    }

    func build() -> String { "{" + parts.joined(separator: ",") + "}" }
}
