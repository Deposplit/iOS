# Deposplit — iOS

The iOS app, plus the Swift port of Shamir's Secret Sharing.

Deposplit splits a secret into *n* shares, gives each to a person you choose, and
reconstructs it from any *k*. Fewer than *k* shares reveal nothing. All cryptography happens
on the device; the relay only stores and forwards bytes it cannot read.

**Design documentation lives in the hub repository** and covers all three platforms:

- [Architecture](https://github.com/Deposplit/deposplit.com/blob/main/docs/architecture.md)
- [Protocol](https://github.com/Deposplit/deposplit.com/blob/main/docs/protocol.md)
- [Security](https://github.com/Deposplit/deposplit.com/blob/main/docs/security.md)
- [Trust model](https://github.com/Deposplit/deposplit.com/blob/main/docs/trust-model.md)
- [Lifecycles](https://github.com/Deposplit/deposplit.com/blob/main/docs/lifecycles.md)
- [Manual testing](https://github.com/Deposplit/deposplit.com/blob/main/docs/testing.md)

This README covers only what is specific to building and running the iOS app. iOS-specific
guidance for Claude Code is in [CLAUDE.md](CLAUDE.md).

## Requirements

- **Xcode 26 or later**, Swift 6
- Deployment target **iOS 26.4** — set as `IPHONEOS_DEPLOYMENT_TARGET`; do not lower it
- macOS, for anything involving the app target or a simulator

## Layout

Two pieces, deliberately separated:

| Path | What |
|---|---|
| `hexagon/` | A local Swift package — the domain. No `UIKit`, `SwiftUI`, `Security` or `URLSession`. |
| `Deposplit/` | The app target — adapters and SwiftUI views. |
| `Deposplit.xcodeproj` | The project. `Package.swift` is in `hexagon/`, not at the repo root. |

The package declares **no external dependencies**. The boundary is enforced by the compiler:
because `hexagon` has no dependency on the frameworks above, an accidental import fails to
build rather than quietly eroding the architecture.

**`hexagon/Sources/`** — `driving_ports/` (`Identity`, `ContactManagement`,
`ShareManagement`, `CatalogManagement`), `driving_adapters/` (the services implementing them,
plus `ShareEncryption`, `CatalogCodec` and `QrFrames`), `driven_ports/` (eleven interfaces:
`IdentityStore`, `ContactRepository`, `ContactRelinkRepository`, `ShareRepository`,
`ShareMetadataRepository`, `SecretRepository`, `KeyConflictRepository`, `ShareRelay`,
`ShareRelayResolver`, `RelaySettings`, `PurchaseRepository`), `value_objects/`, and
`shamir/ShamirSecretSharing.swift`.

**`Deposplit/`** — `api/` (relay client, resolver, defaults), `auth/`
(`KeychainIdentityStore`), `contacts/` and `shares/` (JSON-file repositories), `settings/`,
`purchases/` (StoreKit and the Premium entitlement), `background/` (the daily refresh and its
notification), and `ui/` split by screen: `home`, `contacts`, `deposit`, `secretdetail`,
`sharedetail`, `repair`, `qr`, `settings`, `paywall`, `biometric`, `reconstruction`.

The app target uses `PBXFileSystemSynchronizedRootGroup`, so any `.swift` file placed under
`Deposplit/` is compiled automatically — adding a file needs no `project.pbxproj` edit.

## Build and test

```bash
# from iOS/hexagon/ — no simulator needed, this is what CI runs
swift build
swift test                                  # 235 tests
swift test --filter ShamirSecretSharingTests

# from iOS/ — the app target
xcodebuild build -project Deposplit.xcodeproj -scheme Deposplit \
  -destination 'generic/platform=iOS'

xcodebuild test -project Deposplit.xcodeproj -scheme Deposplit \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Tests use the **Swift Testing** framework (`@Test`), not XCTest. All of them live in
`hexagon/Tests/`; there is no app-target test directory.

> `xcodebuild test` currently fails on this project's development machine with a
> code-signing error on an unsigned test dylib — a machine-level issue, unrelated to app
> code. `xcodebuild build` passes, and the hexagon package's own suite covers the domain.

> On Windows, Swift writes to the Windows Console API, so output is not captured by Git
> Bash. Run `swift test` from PowerShell, Windows Terminal or VS Code.

## Pointing at a local relay

The relay URL is **not** a compile-time switch. `RelayDefaults.fallbackBaseURL` supplies a
single fixed fallback (`https://api.deposplit.com`), and the app resolves its actual default
at runtime through `RelaySettings`, backed by `UserDefaults`.

Start a relay from `deposplit.com/`:

```bash
sbt run -Dconfig.file=conf/localhost.conf
```

The default relay sits behind Premium. Run the app from Xcode and buy it on the paywall: the scheme's
`Deposplit.storekit` handles the purchase locally, so nothing is charged. Then set the default relay
in the app's **Settings** screen:

- `http://localhost:9000` on the Simulator, which shares the host Mac's network stack — no
  App Transport Security exception needed, unlike the Android emulator's `10.0.2.2` alias.
- `http://<your-Mac-LAN-IP>:9000` on a physical device. Also add that address to
  `play.filters.hosts.allowed` in `conf/localhost.conf`.

A contact may additionally carry its own `relayBaseUrl` override, which takes precedence for
that contact's traffic — see the architecture doc on Bring Your Own Relay.

## Biometrics in the Simulator

The Simulator provides enrolment natively: **Features → Face ID → Enrolled**, then
**Features → Face ID → Matching Face** to satisfy a prompt. A Simulator with neither a face nor a
passcode shows the same unavailable state a real device would.

To get past the gate there, set `skipBiometric`, the counterpart of Android's `SKIP_BIOMETRIC`. It is
a launch argument (`-skipBiometric YES`) or a user default rather than a build flag, and release
builds leave it out:

```bash
xcrun simctl spawn booted defaults write com.deposplit.Deposplit skipBiometric -bool YES
```

## Localisation

English and German, in `Deposplit/Localizable.xcstrings`. Both must be kept in sync. The
permission prompts take their English from the `INFOPLIST_KEY_*UsageDescription` build settings
and their German from `Deposplit/InfoPlist.xcstrings`.

## Continuous integration

`.github/workflows/test.yml` runs on every push, on pull requests targeting `main`, and weekly.
On GitHub's macOS 26 image, it runs `swift test` against the `hexagon` package, then builds the
app target for `generic/platform=iOS Simulator`. The build targets the Simulator because a
device build has to be signed for the target's team, Squeng AG's, and CI has neither its
certificates nor an account to fetch them with. It compiles the app without running it, since
there is no app-target test suite. A second job lints the workflows with
[zizmor](https://docs.zizmor.sh), and fails on any finding. Dependabot updates pinned action SHAs
weekly, once a release is a week old.

`.github/workflows/codeql.yml` runs CodeQL code scanning on the Swift and on the workflows, on
pushes and pull requests to `main` and weekly. It is CodeQL's *advanced setup*, because the
*default setup* built the `hexagon` package alone and scanned none of the app under
`Deposplit/`. This workflow builds the app scheme the way `test.yml` does, which compiles both.
The two setups cannot run side by side, so default setup stays off in the repository settings.

## Licence

MIT. Copyright © 2026-2027 [Squeng AG](https://www.squeng.com).

[Shamir's Secret Sharing](hexagon/Sources/shamir/ShamirSecretSharing.swift) is ported from
[privy-io/shamir-secret-sharing](https://github.com/privy-io/shamir-secret-sharing), Copyright 2023
Horkos, Inc., which is licensed under [Apache-2.0](LICENSES/Apache-2.0.txt).
