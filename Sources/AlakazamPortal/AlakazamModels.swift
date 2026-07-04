import Foundation

// Codable DTOs for the /v1 responses. Fields mirror the OpenAPI schemas
// (apidocs/alakazam-v1.yaml) and the shipped Unity/Unreal DTOs 1:1. Every field is
// optional so a partial or TEST-mode ("mock":true) response never fails to decode.

/// Result of creating or importing a world (`POST /v1/worlds`).
public struct WorldResult: Codable, Equatable, Sendable {
    public var worldId: String?
    public var slug: String?
    /// Whether the kernel author landed clean (create branch).
    public var ok: Bool?
    /// `true` when a pre-compiled world was imported verbatim (import branch).
    public var imported: Bool?
    public var cover: String?
    public var schemaVersion: String?
    /// Present and `true` only for TEST-mode (`sk_test_…`) keys — a mocked sandbox response.
    public var mock: Bool?
}

/// Result of creating a character (`POST /v1/characters`).
public struct CharacterResult: Codable, Equatable, Sendable {
    public var id: String?
    public var slug: String?
    public var kind: String?
    public var cover: String?
    public var schemaVersion: String?
    public var mock: Bool?
}

/// Result of forking a world (`POST /v1/worlds/{id}/forks`).
public struct ForkResult: Codable, Equatable, Sendable {
    public var worldId: String?
    public var schemaVersion: String?
}

/// A minted runtime session token (`POST /v1/sessions/token`).
public struct SessionToken: Codable, Equatable, Sendable {
    /// The short-lived signed token the runtime (embed/character) calls authorize with.
    public var token: String?
    /// Seconds until the token expires.
    public var expiresIn: Int?
    public var worldId: String?
    public var slug: String?
    public var jti: String?
}

/// The runtime connect token + world (`POST /v1/sessions/connect`).
public struct ConnectResult: Codable, Equatable, Sendable {
    public var worldId: String?
    public var reactorJwt: String?
    public var expiresIn: Int?
    public var expiresAt: Int?
    /// The world to play, as a generic JSON tree (`world.kind == "character"` for a character).
    public var world: JSONValue?
    /// Present and `true` only for a TEST-mode session token — a fake runtime token.
    public var mock: Bool?
}

/// A fresh runtime connect token for a live session (`POST /v1/sessions/refresh`).
public struct RefreshResult: Codable, Equatable, Sendable {
    public var reactorJwt: String?
    public var expiresIn: Int?
    public var expiresAt: Int?
}

/// The settlement of a closed session (`POST /v1/sessions/end`).
public struct EndResult: Codable, Equatable, Sendable {
    public var ok: Bool?
    /// The actual GPU-seconds recorded for the session.
    public var seconds: Int?
}

/// One character turn (`POST /v1/characters/{id}/say`).
public struct SayResult: Codable, Equatable, Sendable {
    /// What the character says aloud.
    public var reply: String?
    /// The stance id it moved to.
    public var stance: String?
    public var emotion: String?
    /// Running mood + rapport (a generic JSON object, e.g. `{v,a,d,rapport}`).
    public var affect: JSONValue?
    /// An optional thing it DOES this turn (`show_image` | `fetch_object` | `change_location`).
    public var action: JSONValue?
    /// Present and `true` only for a TEST-mode session token — a canned reply.
    public var mock: Bool?
}

/// A `show_image` picture (`POST /v1/characters/{id}/image`).
public struct ImageResult: Codable, Equatable, Sendable {
    /// A `data:…` URI when generated, or an image URL for the base image.
    public var src: String?
    public var generated: Bool?
    /// Present on a graceful fallback (quota hit or generation failed).
    public var detail: String?
    public var mock: Bool?
}

/// Today's usage vs your daily caps (`GET /v1/usage`).
public struct UsageSnapshot: Codable, Equatable, Sendable {
    /// The UTC day these counters cover, e.g. "2026-06-28".
    public var day: String?
    /// Units used today, keyed by kind (generation, session, say, tts, image, …).
    public var usage: [String: Int]?
    /// This app's effective daily caps, keyed by kind.
    public var caps: [String: Int]?
    /// The app's plan label (e.g. "free").
    public var plan: String?
    /// When the daily counters reset (next UTC midnight).
    public var resetsAt: String?

    enum CodingKeys: String, CodingKey {
        case day, usage, caps, plan
        case resetsAt = "resets_at"
    }
}

// ── generic JSON tree ────────────────────────────────────────────────────────

/// A generic, `Codable` JSON value. Used for the "raw" endpoints (`getWorld`,
/// `listWorlds`, `listCharacters`, `editWorld`) and for open-ended object fields
/// (`SayResult.action`, `SayResult.affect`, `ConnectResult.world`) so the SDK never
/// needs to model the full SMWorld graph. Navigate it with the subscripts + typed accessors.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let d = try? c.decode(Double.self) { self = .number(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null:          try c.encodeNil()
        case .bool(let b):   try c.encode(b)
        case .number(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a):  try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    // Convenience accessors for reading the raw endpoints without ceremony.
    public subscript(_ key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }
    public subscript(_ index: Int) -> JSONValue? {
        if case .array(let a) = self, index >= 0, index < a.count { return a[index] }
        return nil
    }
    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var doubleValue: Double? { if case .number(let d) = self { return d }; return nil }
    public var intValue: Int? { if case .number(let d) = self { return Int(d) }; return nil }
    public var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    public var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
}
