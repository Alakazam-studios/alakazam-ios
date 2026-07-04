import Foundation

/// A typed error raised by every ``AlakazamClient`` call.
///
/// Non-2xx HTTP responses map to a case carrying the status code (readable via ``status``),
/// with the three the caller most often branches on broken out explicitly:
///  • ``unauthorized`` (401) — a missing/invalid key or an expired session token.
///  • ``paymentRequired`` (402) — a daily quota or session-minutes budget was exhausted.
///  • ``rateLimited`` (429) — live session capacity was reached; retry later.
/// Transport (URLSession) and JSON-decoding failures get their own cases.
public enum AlakazamError: Error, LocalizedError {
    /// HTTP 401 — authentication required / invalid or expired token.
    case unauthorized(status: Int, detail: String?)
    /// HTTP 402 — a daily quota or session-minutes budget was exhausted.
    case paymentRequired(status: Int, detail: String?)
    /// HTTP 429 — live session capacity reached; back off and retry.
    case rateLimited(status: Int, detail: String?)
    /// Any other non-2xx status.
    case api(status: Int, detail: String?)
    /// A URLSession / networking failure (no HTTP response).
    case transport(Error)
    /// The response body could not be decoded into the expected shape.
    case decoding(Error)
    /// The response was not a valid HTTP response (or a URL could not be formed).
    case invalidResponse

    /// The HTTP status code, when this error came from an HTTP response.
    public var status: Int? {
        switch self {
        case .unauthorized(let s, _),
             .paymentRequired(let s, _),
             .rateLimited(let s, _),
             .api(let s, _):
            return s
        case .transport, .decoding, .invalidResponse:
            return nil
        }
    }

    /// The server-provided detail (usually a JSON `{ error }` body), when present.
    public var detail: String? {
        switch self {
        case .unauthorized(_, let d),
             .paymentRequired(_, let d),
             .rateLimited(_, let d),
             .api(_, let d):
            return d
        case .transport, .decoding, .invalidResponse:
            return nil
        }
    }

    /// Map an HTTP status + body to the right case (401/402/429 special-cased).
    static func from(status: Int, detail: String?) -> AlakazamError {
        switch status {
        case 401: return .unauthorized(status: status, detail: detail)
        case 402: return .paymentRequired(status: status, detail: detail)
        case 429: return .rateLimited(status: status, detail: detail)
        default:  return .api(status: status, detail: detail)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .unauthorized(let s, let d):    return "Alakazam API \(s) (unauthorized): \(d ?? "authentication required")"
        case .paymentRequired(let s, let d): return "Alakazam API \(s) (quota exceeded): \(d ?? "daily quota reached")"
        case .rateLimited(let s, let d):     return "Alakazam API \(s) (rate limited): \(d ?? "capacity reached")"
        case .api(let s, let d):             return "Alakazam API \(s): \(d ?? "")"
        case .transport(let e):              return "Alakazam network error: \(e.localizedDescription)"
        case .decoding(let e):               return "Alakazam decode error: \(e.localizedDescription)"
        case .invalidResponse:               return "Alakazam: invalid response"
        }
    }
}
