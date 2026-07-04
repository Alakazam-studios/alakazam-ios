# Alakazam iOS SDK

`AlakazamPortal` — a thin, dependency-free Swift client for the [Alakazam](https://alakazam.gg)
programmable-worlds API (`https://api.alakazam.gg/v1`). Generate and manage worlds, create
talk-to-able AI characters, and drop an NPC into your app with a few lines. Mirrors the Unity and
Unreal SDKs 1:1.

- **Zero dependencies** — Foundation + AVFoundation only.
- **Async/await** throughout; typed `AlakazamError` carrying the HTTP `.status`.
- **SwiftUI-friendly** — `AlakazamCharacter` is a `@MainActor ObservableObject`.

## Install (Swift Package Manager)

In Xcode: **File ▸ Add Package Dependencies…** and enter:

```
https://github.com/Alakazam-studios/alakazam-ios
```

Or in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Alakazam-studios/alakazam-ios", from: "1.0.0")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "AlakazamPortal", package: "alakazam-ios")
    ])
]
```

Platforms: iOS 15+, macOS 12+.

## The two-token rule

There are two credential kinds — keep them separate:

- **Secret key** (`sk_…`) — creates/edits worlds and **mints session tokens**. It is
  **server/prototype only**. **Never bundle a secret key in a shipped app.**
- **Session token** — short-lived, minted by *your backend* with the secret key. It authorizes the
  runtime character turns (say / tts / image) from the client. Ship this, not the secret key.

Start with an `sk_test_…` key: it runs a **free, mocked sandbox** — every response carries
`mock: true`, no real generation, no billing.

## Quickstart — create a world (prototype / backend)

```swift
import AlakazamPortal

let client = AlakazamClient(secretKey: "sk_test_…")   // test key = free sandbox

let world = try await client.createWorld(
    premise: "A neon rooftop chase at midnight",
    name: "Rooftop Run"
)
print(world.worldId ?? "", world.slug ?? "")

// A public world has a durable, token-free play link:
if let slug = world.slug {
    print(AlakazamClient.publicPlayUrl(slug))   // https://play.alakazam.gg/?play={slug}
}
```

## Quickstart — a talk-to character (drop-in NPC)

Create the character once (backend), then in the app talk to it with a **backend-minted session
token**:

```swift
// 1) Backend / prototype: create the character.
let character = try await client.createCharacter(
    name: "Vex",
    premise: "A wry rooftop fixer who trades in secrets"
)

// 2) App runtime: your backend mints a session token and hands it to the app.
let npc = AlakazamCharacter(
    characterId: character.id ?? "",
    sessionToken: backendMintedSessionToken   // never a secret key in a shipped app
)
npc.onReply = { reply in print(reply.reply ?? "") }
npc.onError = { error in print("error \(error.status ?? -1): \(error)") }

let turn = await npc.say("Who runs this rooftop?")   // replies, then speaks it aloud (autoSpeak)
```

`AlakazamCharacter` handles connect → say → tts. It plays the MP3 reply through `AVAudioPlayer`
(`autoSpeak`), and also surfaces the raw audio bytes via `onTtsAudio` if you want to play them
yourself. `showImage(_:)` asks the character to "show" a picture.

### Minting a session token on your backend

```swift
// Runs where the secret key is safe (your server), NOT in the shipped app:
let session = try await client.mintSession(worldId: character.id ?? "")
// send session.token down to the app
```

## Client surface

Every `AlakazamClient` method is one `/v1` endpoint:

| Method | Endpoint |
|---|---|
| `createWorld` / `importWorld` | `POST /v1/worlds` |
| `getWorld` | `GET /v1/worlds/{id}` |
| `listWorlds` | `GET /v1/worlds` |
| `forkWorld` | `POST /v1/worlds/{id}/forks` |
| `editWorld` | `POST /v1/worlds/{id}/edit` |
| `likeWorld` | `POST /v1/worlds/{id}/like` |
| `createCharacter` | `POST /v1/characters` |
| `listCharacters` | `GET /v1/characters` |
| `mintSession` | `POST /v1/sessions/token` |
| `connectSession` | `POST /v1/sessions/connect` |
| `refreshSession` | `POST /v1/sessions/refresh` |
| `trackSession` | `POST /v1/sessions/track` |
| `endSession` | `POST /v1/sessions/end` |
| `characterSay` | `POST /v1/characters/{id}/say` |
| `characterTts` | `POST /v1/characters/{id}/tts` |
| `characterImage` | `POST /v1/characters/{id}/image` |
| `getUsage` | `GET /v1/usage` |
| `publicPlayUrl` | — (static helper) |

## Error handling

```swift
do {
    let world = try await client.createWorld(premise: "…")
} catch let error as AlakazamError {
    switch error {
    case .unauthorized:    // 401 — bad/expired key or token
    case .paymentRequired: // 402 — daily quota / session-minutes exhausted
    case .rateLimited:     // 429 — live capacity reached; retry later
    default:               // error.status has the HTTP code
    }
}
```

## Key storage

`AlakazamAuth` stores the secret key in the **Keychain** (`getApiKey` / `setApiKey` / `clearApiKey`
/ `hasApiKey`) and setup/consent flags in `UserDefaults`. This is for prototype/backend use — a
shipped app should hold only a session token.

## Docs

- API reference: https://docs.alakazam.gg
- Account & keys: https://play.alakazam.gg/account
