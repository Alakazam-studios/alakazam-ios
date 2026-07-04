import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(Combine)
import Combine
#endif

/// Drop-in AI character (NPC) backed by an Alakazam talk-to character. Handles the session token +
/// the say / tts / image turn loop, and plays the spoken reply through `AVAudioPlayer`.
///
/// A SwiftUI-friendly `@MainActor ObservableObject`: bind `isConnected` / `lastReply`, or wire the
/// `onReply` / `onError` / `onConnected` / `onTtsAudio` callbacks.
///
/// Setup: pass the `characterId` (from ``AlakazamClient/createCharacter(name:premise:authored:frameB64:)``)
/// and, in a SHIPPED app, a `sessionToken` minted by YOUR backend — never ship a secret key (the
/// two-token rule). In a prototype you may pass a `secretKey` and leave `sessionToken` nil; the
/// character mints one on first use.
@MainActor
public final class AlakazamCharacter: ObservableObject {
    /// The character id from `createCharacter` (`POST /v1/characters`).
    /// Changing it invalidates any cached session — a token minted for the old id is never
    /// reused against a new one.
    public var characterId: String {
        didSet { if oldValue != characterId { invalidateSession() } }
    }
    /// The world id to open a session for. For a talk-to character this MUST equal `characterId`
    /// (the say/tts/image routes enforce it). Leave `nil` to default to `characterId`.
    /// Changing it invalidates any cached session (see `characterId`).
    public var worldId: String? {
        didSet { if oldValue != worldId { invalidateSession() } }
    }
    /// A session token minted by YOUR backend. Leave `nil` to mint one with a stored/passed secret
    /// key (prototyping only).
    public var sessionToken: String?
    /// API base. Defaults to `https://api.alakazam.gg`.
    public let apiBaseUrl: String
    /// Speak replies aloud automatically after `say(_:)`.
    public var autoSpeak: Bool

    /// `true` once a session token is in hand.
    @Published public private(set) var isConnected: Bool = false
    /// The most recent character turn.
    @Published public private(set) var lastReply: SayResult?

    /// Fired with the character's reply + stance on each turn.
    public var onReply: ((SayResult) -> Void)?
    /// Fired on any error (network / auth / quota).
    public var onError: ((AlakazamError) -> Void)?
    /// Fired when the connected state changes.
    public var onConnected: ((Bool) -> Void)?
    /// Fired with the raw TTS MP3 bytes each time a line is synthesized (before playback).
    public var onTtsAudio: ((Data) -> Void)?

    private let client: AlakazamClient
    #if canImport(AVFoundation)
    private var player: AVAudioPlayer?
    #endif

    /// - Parameters:
    ///   - characterId: The character id from `createCharacter`.
    ///   - worldId: The session world id (defaults to `characterId`).
    ///   - sessionToken: A backend-minted session token (production). Leave `nil` to mint in-app (prototype).
    ///   - apiBaseUrl: API base. Defaults to `https://api.alakazam.gg`.
    ///   - secretKey: Prototype-only secret key for in-app minting; never ship one. If `nil`, `AlakazamAuth.getApiKey()` is used.
    ///   - autoSpeak: Speak replies aloud after `say(_:)` (default `true`).
    public init(characterId: String,
                worldId: String? = nil,
                sessionToken: String? = nil,
                apiBaseUrl: String = AlakazamClient.defaultBaseUrl,
                secretKey: String? = nil,
                autoSpeak: Bool = true) {
        self.characterId = characterId
        self.worldId = worldId
        self.sessionToken = sessionToken
        self.apiBaseUrl = apiBaseUrl
        self.autoSpeak = autoSpeak
        self.client = AlakazamClient(secretKey: secretKey, baseUrl: apiBaseUrl)
    }

    /// Ensure we have a session token (minting one with the secret key if needed).
    /// Returns `false` (and reports via `onError`) if no token could be obtained.
    @discardableResult
    public func connect() async -> Bool {
        do { _ = try await ensureToken(); return true }
        catch { fail(error); return false }
    }

    /// Return a usable session token, minting one in prototype mode if none is cached. Throws
    /// instead of swallowing errors so callers can recover (see `withSessionRetry`).
    private func ensureToken() async throws -> String {
        if let token = sessionToken, !token.isEmpty {
            setConnected(true)
            return token
        }
        let id = (worldId?.isEmpty == false) ? worldId! : characterId
        let minted = try await client.mintSession(worldId: id)
        guard let token = minted.token, !token.isEmpty else {
            throw AlakazamError.unauthorized(
                status: 401,
                detail: "Could not mint a session token. A shipped app must supply a backend-minted sessionToken.")
        }
        sessionToken = token
        setConnected(true)
        return token
    }

    /// Run a session-authorized call, recovering ONCE from an expired/invalid session token.
    /// On `.unauthorized`: drop the cached connection; in prototype mode (a secret key is
    /// available) re-mint a fresh token and retry the call a single time; otherwise surface a
    /// clear `.unauthorized` telling the app to supply a fresh backend-minted sessionToken.
    /// Single retry only — never loops.
    private func withSessionRetry<T>(_ call: (String) async throws -> T) async throws -> T {
        let token = try await ensureToken()
        do {
            return try await call(token)
        } catch let error as AlakazamError {
            guard case .unauthorized = error else { throw error }
            // token likely expired — drop the cached connection
            setConnected(false)
            sessionToken = nil
            guard client.hasSecretKey else {
                // shipped app: cannot self-heal without a secret key
                throw AlakazamError.unauthorized(
                    status: error.status ?? 401,
                    detail: "Session token expired or invalid. Supply a fresh backend-minted sessionToken — a shipped app cannot re-mint without a secret key.")
            }
            let fresh = try await ensureToken()   // single re-mint, prototype only
            return try await call(fresh)
        }
    }

    /// Send what the player said; fire `onReply` with the character's response. Speaks it aloud too
    /// when `autoSpeak` is set.
    @discardableResult
    public func say(_ playerText: String) async -> SayResult? {
        do {
            let result = try await withSessionRetry { token in
                try await self.client.characterSay(self.characterId, sessionToken: token, text: playerText)
            }
            lastReply = result
            onReply?(result)
            if autoSpeak, let reply = result.reply, !reply.isEmpty {
                await speak(reply)
            }
            return result
        } catch {
            fail(error)
            return nil
        }
    }

    /// Synthesize + play a line in the character's voice. Surfaces the MP3 bytes via `onTtsAudio`.
    public func speak(_ line: String) async {
        do {
            let mp3 = try await withSessionRetry { token in
                try await self.client.characterTts(self.characterId, sessionToken: token, text: line)
            }
            guard !mp3.isEmpty else { return }
            onTtsAudio?(mp3)
            play(mp3)
        } catch {
            fail(error)
        }
    }

    /// Ask the character to "show" a picture. Returns the image src (data-URI or URL).
    @discardableResult
    public func showImage(_ prompt: String? = nil) async -> String? {
        do {
            let result = try await withSessionRetry { token in
                try await self.client.characterImage(self.characterId, sessionToken: token, prompt: prompt)
            }
            return result.src
        } catch {
            fail(error)
            return nil
        }
    }

    // MARK: - internals

    private func play(_ mp3: Data) {
        #if canImport(AVFoundation)
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        do {
            let audioPlayer = try AVAudioPlayer(data: mp3)
            audioPlayer.prepareToPlay()
            audioPlayer.play()
            self.player = audioPlayer
        } catch {
            fail(AlakazamError.transport(error))
        }
        #endif
    }

    private func setConnected(_ value: Bool) {
        if isConnected != value { isConnected = value }
        onConnected?(value)
    }

    /// Drop any cached session so the next call re-mints (prototype) or requires a freshly
    /// supplied token (shipped). Called when `characterId`/`worldId` change so a token minted
    /// for the old id is never reused against a new one.
    private func invalidateSession() {
        sessionToken = nil
        setConnected(false)
    }

    private func fail(_ error: Error) {
        let mapped = (error as? AlakazamError) ?? .transport(error)
        onError?(mapped)
    }
}
