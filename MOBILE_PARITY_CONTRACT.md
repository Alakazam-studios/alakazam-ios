# Alakazam Mobile SDKs — Parity Contract (iOS + Android)

Design spec for the **iOS (Swift)** and **Android (Kotlin)** SDKs. They mirror the shipped
Unity/Unreal SDKs and the [`/v1` contract](PARITY_CONTRACT.md) 1:1. **`/v1`-only from day one — no
Layer-S** (the stylization controller was removed from all SDKs; mobile never had it). The oracle for
the surface is the shipped `AlakazamClient` in `sdk/unity` + `sdk/unreal` and the OpenAPI spec
(`apidocs/alakazam-v1.yaml`).

Two standalone repos, published public to the same org as Unity/Unreal:
- **`github.com/Alakazam-studios/alakazam-ios`** — SwiftPM package, product `AlakazamPortal`.
- **`github.com/Alakazam-studios/alakazam-android`** — Gradle/Kotlin library, package `com.alakazam.portal` (Maven coord `gg.alakazam:portal`).

---

## 1. Shared surface (both engines mirror this)

### `AlakazamClient` — thin wrapper over `/v1` (every method = one endpoint)

| Method | HTTP | Auth | Returns |
|---|---|---|---|
| `createWorld(premise, name?, frameUrl?, frameB64?, pov?)` | POST `/v1/worlds` | secret | `WorldResult {worldId, slug, cover, mock}` |
| `importWorld(worldJson, name?, description?)` | POST `/v1/worlds` (import branch) | secret | `WorldResult {worldId, slug, imported}` |
| `getWorld(id)` | GET `/v1/worlds/{id}` | secret | raw JSON (`world` nested) |
| `listWorlds(limit=20, cursor?)` | GET `/v1/worlds` | secret | `{worlds, nextCursor}` |
| `forkWorld(id)` | POST `/v1/worlds/{id}/forks` | secret | `{worldId}` |
| `editWorld(id, instruction)` | POST `/v1/worlds/{id}/edit` | secret | `{world, diagnostics, reply}` |
| `likeWorld(id)` | POST `/v1/worlds/{id}/like` | publishable ok | — |
| `createCharacter(name, premise, authored=true, frameB64?)` | POST `/v1/characters` | secret | `CharacterResult {id, slug, kind, mock}` |
| `listCharacters(limit=20, cursor?)` | GET `/v1/characters` | secret | `{characters, nextCursor}` |
| `mintSession(worldId, playerIdentity?, origin?, ttlSeconds?)` | POST `/v1/sessions/token` | secret | `SessionToken {token, expiresIn, slug}` |
| `connectSession(sessionToken)` | POST `/v1/sessions/connect` | session | `{worldId, reactorJwt, world}` |
| `refreshSession(sessionToken)` | POST `/v1/sessions/refresh` | session | `{reactorJwt, expiresIn}` |
| `trackSession(sessionToken, reactorSessionId)` | POST `/v1/sessions/track` | session | — |
| `endSession(sessionToken)` | POST `/v1/sessions/end` | session | `{ok, seconds}` |
| `characterSay(characterId, sessionToken, text)` | POST `/v1/characters/{id}/say` | session | `SayResult {reply, stance, emotion, action}` |
| `characterTts(characterId, sessionToken, text)` | POST `/v1/characters/{id}/tts` | session | `ByteArray`/`Data` (audio/mpeg) |
| `characterImage(characterId, sessionToken, prompt)` | POST `/v1/characters/{id}/image` | session | `{src, generated}` |
| `getUsage()` | GET `/v1/usage` | secret/publishable | `{day, usage, caps, plan}` |
| `publicPlayUrl(slug)` | — (static) | — | `String` → `https://play.alakazam.gg/?play={slug}` |

**Optional-param omission rule (must match Unity/Unreal):** empty optionals are OMITTED from the
request body (never sent as `""`); `ttlSeconds` sent only when `> 0`; `frameB64`/`frameUrl` seed
creation; `cursor` paginates. Same fields, casing, and omissions as the other engines.

### `AlakazamCharacter` — drop-in NPC (session → say → speak)
Wraps mint→connect→say→tts. Exposes: `say(text)`, `speak(line)`, `showImage(prompt)`; callbacks
`onReply(SayResult)`, `onError`, `onConnected(Bool)`, `onTtsAudio(bytes)`. In the editor/prototype it
may mint with a stored secret key; **in a shipped app it takes a backend-minted `sessionToken`** (the
two-token rule) and never holds the secret key.

### `AlakazamAuth` — key store + config
`getApiKey / setApiKey / clearApiKey / hasApiKey / isSetupComplete` + consent flags. Base URL default
`https://api.alakazam.gg`. Docs `https://docs.alakazam.gg`, account `https://play.alakazam.gg/account`.

---

## 2. iOS (Swift) specifics
- **SwiftPM package** `AlakazamPortal` (`Package.swift`, platforms iOS 15+ / macOS 12+ so the gate runs on the Mac). **Zero external deps** — Foundation only.
- Networking: `URLSession` + `async/await`; models are `Codable` structs; errors → a typed `AlakazamError`.
- Key store: **Keychain** (secret key), `UserDefaults` for consent/setup flags. Secret key is prototype/backend-side only; never bundle it in a shipped app.
- TTS playback: `AVFoundation` (`AVAudioPlayer` on the returned MP3 `Data`). `AlakazamCharacter` is a `@MainActor` `ObservableObject` (SwiftUI-friendly) with `async` methods + Combine-style callbacks.
- **Gate G-iOS:** `swift build` (debug, host) must succeed; plus `xcodebuild -scheme AlakazamPortal -destination 'generic/platform=iOS' build` against the iphoneos SDK (Xcode 16 present). Warnings ok, errors not.

## 3. Android (Kotlin) specifics
- **Gradle library** module `com.alakazam.portal` (AAR), `minSdk 24`, Kotlin + coroutines. Keep runtime deps minimal (kotlinx-coroutines; no Retrofit/OkHttp required).
- Networking: `java.net.HttpURLConnection` on `Dispatchers.IO` (suspend functions); JSON via `org.json` (bundled in Android) to avoid a serialization dep — DTOs are small data classes. **Core client + DTOs are pure-Kotlin/JVM (no `android.*`)** so they compile-check without the Android SDK.
- Key store: **`EncryptedSharedPreferences`** (androidx.security) for the secret key; `SharedPreferences` for consent. Thin `android.*` layer, isolated from the pure-JVM core.
- TTS playback: `android.media.MediaPlayer` on the MP3 bytes. `AlakazamCharacter` is lifecycle-aware (callbacks on the main looper).
- **Gate G-Android:** install a license-free toolchain — `brew install kotlin` (brings a JDK) + Android cmdline-tools for a platform `android.jar`. Compile the **pure-Kotlin core** with `kotlinc` (no android.jar) and the **android layer** with `kotlinc -classpath android.jar` (or `gradlew :assembleRelease` if the SDK installs cleanly). Must compile clean.

---

## 4. Global rules (same as PARITY_CONTRACT §4)
- Match idiomatic style per platform. No Layer-S, no stylization, no `ws://`, no raw IPs, no infra hosts — only the public `alakazam.gg` domains.
- Secret keys never bundled in a shipped build; runtime uses a backend-minted session token.
- No backend internals in code or comments (no model/pipeline names) — thin client over the public `/v1` contract only.
- Semantically-identical payloads across ALL four engines (Unity, Unreal, iOS, Android): same fields, casing, order, omissions.
- If blocked, leave `// TODO(P0-BLOCKED): <why>` — never fake it.

## 5. Verification (per engine, implement-verify-loop)
Compile-gate first (G-iOS / G-Android), then 3–5 adversarial checkers on dimensions: **cross-engine
parity** (surface matches Unity/Unreal + OpenAPI), **`/v1` correctness** (endpoints, payload omission,
auth per method), **platform idiom** (Swift concurrency / Kotlin coroutines + lifecycle), **key
handling/security** (no secret in shipped build, Keychain/EncryptedSharedPreferences), **regression**
(no Layer-S / infra leakage). Iterate until a full round is clean.
