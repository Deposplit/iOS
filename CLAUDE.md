# CLAUDE.md — iOS

Guidance for Claude Code working in this repository. Platform-specific only; the shared
design is documented in the hub repository.

## Context, in ten lines

Deposplit splits a secret into *n* shares using Shamir's Secret Sharing, gives each to a
contact, and reconstructs it from any *k*. Fewer than *k* shares reveal nothing.

Identity is a keypair, not an account: an ML-DSA-65 pair for authenticating to the relay and
an X-Wing pair for encryption, both post-quantum and generated at first launch. Contacts
exchange public keys out of band — a QR code in person — never through a server. The relay stores and forwards
opaque ciphertext and cannot decrypt anything or learn who anybody is. Holders decrypt their
share at pickup and keep the **plaintext** locally, re-encrypting fresh to the requester's
*current* key at retrieval; that is what lets social recovery work after key loss. Retrieval
needs the holder's consent, which is the real protection — not the keypair.

Read before changing anything non-trivial:
[architecture](https://github.com/Deposplit/deposplit.com/blob/main/docs/architecture.md) ·
[protocol](https://github.com/Deposplit/deposplit.com/blob/main/docs/protocol.md) ·
[security](https://github.com/Deposplit/deposplit.com/blob/main/docs/security.md) ·
[trust model](https://github.com/Deposplit/deposplit.com/blob/main/docs/trust-model.md) ·
[lifecycles](https://github.com/Deposplit/deposplit.com/blob/main/docs/lifecycles.md) ·
[interaction](https://github.com/Deposplit/deposplit.com/blob/main/docs/interaction.md).
Open work is tracked in the hub's
[TODO.md](https://github.com/Deposplit/deposplit.com/blob/main/TODO.md).

## Toolchain

- Xcode 26+, Swift 6, `swift-tools-version: 6.0`
- Deployment target **iOS 26.4** (`IPHONEOS_DEPLOYMENT_TARGET`); the package also declares
  macOS 26.0 so the domain can be tested off-device. Do not lower either.
- **SwiftUI only.** No storyboards, and no UIKit beyond a `UIViewRepresentable` or
  `UIViewControllerRepresentable` where there is genuinely no SwiftUI equivalent. There are two:
  the QR scanner, and `VerbatimTextEditor` for the secret, because `TextEditor` cannot turn off
  smart quotes, smart dashes or smart spacing.
- **Swift Testing** (`@Test`), not XCTest.

> **`Info.plist` lives at the repository root, and that is not where Xcode would have put it.**
> The app target sets `GENERATE_INFOPLIST_FILE = YES` and carries most keys as `INFOPLIST_KEY_*`
> build settings in both configurations. That works for strings and for the handful of
> array-valued keys Xcode knows by name, and **not** for an arbitrary array key — which is why the
> file exists at all. It carries exactly two: `UIBackgroundModes` (`fetch`) and
> `BGTaskSchedulerPermittedIdentifiers` (`com.deposplit.custody-refresh`). `INFOPLIST_FILE` names
> it and `GENERATE_INFOPLIST_FILE` stays `YES`, so the `INFOPLIST_KEY_*` settings keep merging in
> on top.
>
> It is **not** under `Deposplit/`, and must never be moved there. That directory is a
> `PBXFileSystemSynchronizedRootGroup`, so anything dropped into it joins the target
> automatically — the convenience that makes new `.swift` files free, and the trap that would
> sweep a `.plist` into Copy Bundle Resources as a second Info.plist.
>
> Get this wrong and nothing tells you: the build succeeds, CI succeeds, and the background pass
> is simply inert. `BGTaskScheduler.submit` throws and the throw is swallowed, because it also
> throws on the Simulator and on a device with Background App Refresh off — neither of which is
> worth a word on screen. What catches it is reading the **built** app's plist:
>
> ```bash
> plutil -p <DerivedData>/Build/Products/Debug-iphonesimulator/Deposplit.app/Info.plist \
>   | grep -E -A 3 'BGTaskSchedulerPermittedIdentifiers|UIBackgroundModes'
> ```

## The boundary, enforced by the compiler

| Path | May import |
|---|---|
| `hexagon/Sources/…` | `Foundation` and `CryptoKit` — **nothing else** |
| `Deposplit/…` | Anything; add `import hexagon` to use domain types |

`hexagon/Package.swift` declares **no external dependencies**, and in particular no
`Security`, `UIKit`, `SwiftUI` or `URLSession`. That is what makes an accidental import a
build error instead of a slow erosion. If domain code seems to need one of those, the logic
belongs in an adapter in `Deposplit/` instead.

The app target uses `PBXFileSystemSynchronizedRootGroup` (Xcode 16+): **any `.swift` file
placed under `Deposplit/` is compiled automatically.** Adding an adapter or a view needs no
`project.pbxproj` edit.

## Platform decisions worth preserving

- **Private keys live in the Keychain**, not the Secure Enclave. The Enclave has
  ML-DSA-65 but no X-Wing, so `decKey` could not live there — software Keychain it is:
  `kSecClassGenericPassword`, service `com.deposplit.Deposplit`, accessibility
  `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. What is stored is the 32-byte seed of each key
  (`seedRepresentation`), not the expanded key.
- **Account strings**: `verify.public`, `enc.public`, `sign.private`, `dec.private`, plus
  `dec.private.previous` — the key-agreement key displaced by the last rotation, kept one
  generation so a share sealed before the rotation can still be opened at pickup. The
  pseudonym and the `registered` flag live in `UserDefaults`, not the Keychain.
- **Every box is CryptoKit's HPKE**, base mode with X-Wing, HKDF-SHA256 and ChaCha20-Poly1305,
  a combination `IdentityService` spells out because CryptoKit predefines X-Wing only with AES-GCM:
  `HPKE.Sender(recipientKey:ciphersuite:info:)` seals with a fresh encapsulation that the sender
  cannot undo, so only the recipient's `HPKE.Recipient` opens it — never the device that sealed it.
  The `info` is `"deposplit-share"` for shares and `"deposplit-label"` for labels, so a label box
  and a share box never share a key. Opening needs only this device's own `decKey`.
- **Box wire format is `suiteTag(1) || enc(1120) || ciphertext+tag`** — the suite tag (`0x03`), then
  `sender.encapsulatedKey`, then what `sender.seal` returns. The leading tag is easy to forget
  when hand-checking bytes.
- **Request signing**: `CryptoKit.SHA256.hash(data:)` for the body hash, `key.signature(for:)`
  for ML-DSA-65.
- **`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`** is set in build settings, so all types are
  `@MainActor` by default. Async network calls suspend rather than block, and the CPU-bound
  work here (QR generation, secret sharing) is fast enough to stay on the main actor.
- **The accent colour is the launcher icon's teal**, in `Assets.xcassets/AccentColor.colorset`:
  `#006971` for Any, `#00929D` for Dark. Both are darker than the icon's `#3EB2BE` on purpose,
  because SwiftUI puts white labels on tinted buttons and white on `#3EB2BE` is 2.5:1. The light
  value is Android's Material `primary`, so both apps show the same teal, at 6.4:1. The dark
  value is the lightest teal whose white label still matches dark `systemBlue`, and it stays
  above 4.5:1 as tinted text on `#1C1C1E`. Where Android draws in `colorScheme.primary`,
  draw in `Color.accentColor`, never `.blue`. Red, orange, yellow and green stay system colours,
  and fonts stay the system's.
- **`@Observable`**, not `ObservableObject`/`@Published`, for every view model.
- **`NavigationStack`**, not the deprecated `NavigationView`.
- QR scanning uses **`DataScannerViewController`** (VisionKit). Its representable wrapper is
  deliberately `internal` rather than `private`. QR generation uses CoreImage and is
  synchronous and MainActor-safe.
- **My QR code is a loop of codes.** `QrFrames` in the hexagon splits the payload and collects the
  frames, because the app target has no tests. Android and phon split it into the very same frames.
  The scanner listens to `didUpdate` as well as `didAdd`, since a code that changes in place may be
  reported as the same item with new contents.
- Catalog backup uses SwiftUI's **`.fileExporter` / `ShareLink` / `.fileImporter`** — the
  counterpart to Android's Storage Access Framework.
- **One background task, `com.deposplit.custody-refresh`**, defined in `background/`. It is
  registered by `.backgroundTask(.appRefresh(…))` on the `WindowGroup`, and a fresh
  `BGAppRefreshTaskRequest` is submitted at launch, on `scenePhase == .background`, and at the end
  of every run — the modifier does not reschedule itself, so a pass that returns without
  submitting ends the chain. One pass is `syncInbox()` and nothing else, so heartbeats and pickups
  do not wait for somebody to open the app. It is the only scheduled work in the app, so a second
  one arriving is worth questioning.
- **A locked iPhone sits a pass out.** Keys are `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, so
  `IdentityIntegrity.unreadable` means this pass cannot sign; it returns before touching the
  network. Android has no such case and says so in its own worker's comment.
- **`CustodyRefresh` is `@MainActor` for a reason that is not style.** `.backgroundTask` takes a
  `@Sendable` closure, while `hexagon/Package.swift` declares no default isolation — so
  `ShareService` is neither isolated nor `Sendable`. A class isolated to a global actor *is*
  `Sendable`, which is what lets one cross into that closure and carry the services with it.
- **One notification, and it names nobody.** `background/RequestNotifier` posts a single sentence
  when a retrieval is waiting: no contact name, no label, no count — which is why `announce` takes
  request **ids** and not rows. A pending removal posts nothing at all. Authorisation is asked the
  first time this device holds a share, never at launch, and an explanation precedes the system
  prompt because iOS raises that prompt exactly once in an app's lifetime.
- **A relay on the local network needs the Local Network permission.** iOS asks the first time
  the app connects to a LAN address — a relay somebody runs at home, or the Mac during
  development — and `INFOPLIST_KEY_NSLocalNetworkUsageDescription`, set in both configurations,
  says why. Plain HTTP to an IP address needs no App Transport Security exception, because ATS
  does not apply to IP addresses; a `.local` name would need `NSAllowsLocalNetworking`, which
  the app does not carry.

> **Swift structs have no `copy()`, and this has already caused two silent-data-loss bugs.**
> `Contact` is reconstructed through its memberwise initialiser in `ContactService`
> (`updateContact`, `markKeyCompromised`) and at every heartbeat-mutation site in
> `ShareService`. **Every new field must be threaded through all of them by hand**, or it is
> silently reset the next time a contact is touched. Kotlin's and Scala's `copy()` carry
> unlisted fields forward automatically; Swift does not. When adding a field to `Contact`,
> grep for every `Contact(` construction site before assuming you are done.

## Biometrics

`ui/biometric/BiometricGate.swift` is pure `Foundation` + `LocalAuthentication`, with no
SwiftUI import. It uses the Swift-concurrency-native
`evaluatePolicy(_:localizedReason:) async throws -> Bool` overload directly — no
completion-handler bridging. `LAContext.canEvaluatePolicy` needs no host view or activity
reference, unlike Android's `BiometricManager.from(context)`, so nothing here depends on the
calling view.

The policy is **`.deviceOwnerAuthentication`, not `.deviceOwnerAuthenticationWithBiometrics`** —
the counterpart of Android's `BIOMETRIC_STRONG | DEVICE_CREDENTIAL`. Biometrics still come
first; the passcode is what a face that will not be recognised, or was never enrolled, falls
back to, and without it the owner is locked out of their own secret. That leaves
`.passcodeNotSet` as the only state worth explaining, so `AuthAvailability` carries no *no
sensor* case: a phone without a sensor authenticates by passcode like any other.

`INFOPLIST_KEY_NSFaceIDUsageDescription` is set in **both** build configurations. Face ID
requires an Info.plist usage description; Touch ID does not.

**`skipBiometric`** is Android's `SKIP_BIOMETRIC` in the form iOS has for it: the Simulator
enrols a face (Features → Face ID → Enrolled, then Matching/Non-matching Face), but one with no
enrolment usually has no passcode to fall back on either, which leaves the reconstruct path
unreachable there. It reads through `UserDefaults`, which folds launch arguments in on its own, so either
route sets it and neither touches `project.pbxproj`:

```bash
# Edit Scheme → Run → Arguments. The scheme is tracked, so that edit is for running, not committing.
-skipBiometric YES

# Or, leaving the scheme alone:
xcrun simctl spawn booted defaults write com.deposplit.Deposplit skipBiometric -bool YES
```

`#if DEBUG` keeps the bypass out of a release build, exactly as Android hard-codes `false` in
its release build type.

## Purchases

The freemium unlock is one non-consumable, `com.deposplit.premium`. `StoreKitPurchaseStore`
owns products, purchase and restore; `UserDefaultsPurchaseRepository` is the cache it writes
through, and the cache is what the hexagon's `PurchaseRepository` port reads — synchronously,
so the domain needs neither `async` nor the network to know what this device owns.

**StoreKit Testing in Xcode is the Simulator-native equivalent of the Face ID enrolment
simulation above**, so iOS needs no fake-Premium build flag (Android does, because Google
Play Billing has no offline mode at all). `Deposplit.storekit` at the repository root defines
the product locally and is attached to the shared scheme as a
`StoreKitConfigurationFileReference`, so **no App Store Connect record is required**: the
unlock can be bought for real in the Simulator, and Debug → StoreKit → Manage Transactions
deletes the transaction again to get back to the locked state. Local testing needs no In-App
Purchase entitlement either.

> **The scheme's `StoreKitConfigurationFileReference` path resolves relative to
> `Deposplit.xcodeproj/xcshareddata/`**, not to the `xcschemes/` folder the scheme file sits
> in — so a `Deposplit.storekit` beside the project is `../../`, and `../../../` lands above
> the repository. Getting it wrong is silent: `xcodebuild build` never reads the launch
> action, so the local build and CI both stay green while the Simulator shows a paywall with
> no price and no Buy button. Set it through Edit Scheme → Run → Options and Xcode writes the
> path itself.

The App Store **Sandbox** — a sandbox Apple ID against Apple's servers — is a different
thing, and does need a device and an App Store Connect record. That is a pre-ship rehearsal,
not a development dependency.

## Build and test

```bash
# from hexagon/ — no simulator needed; CI runs this
swift build
swift test                                  # 235 tests
swift test --filter ShareServiceTests

# from the repo root — the app target; CI builds it too, for the simulator (see below)
xcodebuild build -project Deposplit.xcodeproj -scheme Deposplit \
  -destination 'generic/platform=iOS'

xcodebuild test -project Deposplit.xcodeproj -scheme Deposplit \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

All tests live in `hexagon/Tests/` — a flat directory, thirteen files. **There is no
app-target test directory**; do not go looking for one.

> `xcodebuild test` fails on the development machine with a code-signing error on an
> unsigned `DeposplitTests.xctest` dylib. This is a machine-level issue unrelated to app
> code: `xcodebuild build` passes clean, and the domain is covered by the hexagon suite.
> CI skips the test step for the same reason — signing an xctest bundle needs a provisioning
> profile it does not have, and there is no app-target suite to run.

**CI builds the app target as well as the hexagon.** That was not true until recently, and the
gap was easy to miss: `swift test` covers `hexagon/` only, so everything under `Deposplit/` —
the Keychain store, the API adapter, every view — could reach `main` having been compiled by
nothing but the author's own Xcode. Written from Windows, where there is no Swift toolchain at
all, it would have been compiled by nothing whatsoever.

CI targets `generic/platform=iOS Simulator` where the command above targets the device. The
target uses automatic signing with Squeng AG's team (`DEVELOPMENT_TEAM = 2R4VM7C354`), and CI
has neither that team's certificates nor an Apple Account to fetch them with, so a device build
cannot be signed there, while a simulator build signs nothing and compiles the same Swift.

> **On Windows there may be no Swift toolchain at all.** Check with `Get-Command swift`
> before assuming iOS changes can be verified locally — a previous note claiming Swift was
> installed went stale. When it is unavailable, iOS changes can still be written correctly
> by mirroring the already-verified Kotlin or Scala implementation line for line, but must
> be **flagged as unverified** and handed off for a real `swift build` / `swift test` run on
> a Mac. Do not report such a change as tested.

Manual end-to-end flows are in the hub's
[testing.md](https://github.com/Deposplit/deposplit.com/blob/main/docs/testing.md).

## Localisation

German and English in `Deposplit/Localizable.xcstrings`. Xcode auto-extracts strings but
leaves the `"de"` `stringUnit` empty, so new strings need filling in by hand. Established
terminology: *Abrufanfrage* (retrieval request), *Verwahrer* (holder), *Bestand* (inventory).
*Verwahrer* follows *verwahren*, the verb the German uses for holding a share throughout — and
not *Inhaber*, which names the party entitled to a thing (Kontoinhaber, Rechteinhaber) and so
says the one thing a holder is not.
The reader is addressed formally, with *Sie*, and never with *du* — the hub's `CLAUDE.md`
carries that rule and the `Ihr`/*their* trap that comes with it. Plurals use
`variations.plural` with `one` and `other`.

The system's permission prompts are the exception. Their English lives in the
`INFOPLIST_KEY_*UsageDescription` build settings, and their German in
`Deposplit/InfoPlist.xcstrings`, keyed by the Info.plist key. Only the `de` half of that catalog
is compiled — the English comes straight from the build setting — so a new usage description
needs its German added there by hand, and a reworded one needs its German reworded too.

> **Watch for the `String` vs `LocalizedStringKey` trap.** A view that takes `title: String`
> and passes it to `Text` silently defeats localisation — the string is interpolated rather
> than looked up, so it stays in English with no warning. This has bitten twice. When adding
> a view that displays caller-supplied text, take `LocalizedStringKey`.

## House style

- Match the surrounding code. Value objects are `struct`s, usually `Codable` — which is why
  the local repositories can persist domain types directly, unlike Android's hand-written
  catalog codec.
- Ports are `protocol`s named for the capability, not the implementation.
- Line endings are CRLF; `core.autocrlf` handles conversion, so do not hand-convert.
- Every source file we create or change carries the MIT licence header, worded as in the hub's and
  Android's files: a `/* … */` comment above the imports, with the line
  `Copyright (c) 2026-2027 Squeng AG`. Add the header where it is missing, and move an older line's
  end year to the current one. Do it to the files being changed anyway, not as a sweep. In
  `Package.swift`, `// swift-tools-version` has to stay the first line.
- Do not reference work items by number in comments. Say what the code does and why.
- Changes to shared concepts — ports, value objects, canonical byte constructions — should
  land on Android and the relay too. `PayloadCanonical` in particular is **append-only**, and
  its cross-platform vector tests must be updated in lockstep. Note that CryptoKit produces
  *hedged* (non-deterministic) signatures, so iOS vector tests assert canonical-byte equality
  and verification against a fixed signature, rather than reproducing the signature bytes.
