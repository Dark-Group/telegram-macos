# State

Updated: 2026-12-28

**Now:** S1 is done except for one test, which the user postponed. Messenger starts with our API ID, both update channels are off, the user signed in to their own account on 2026-12-28, and the session survives restarts. Committed on the branch `s1-clean-build`, with a pull request into `main` of `Dark-Group/telegram-macos`.

**Postponed test of S1:** send, receive, edit and delete a message with a second account, when the user has one or after all stages are built.

**Next:** L1 (Touch ID without the Mac password), then L2 and L3, then S2. L1 does not wait for the second account; what it needs (S1 committed, one signed-in account) is there.

## Build and run

Needed once per checkout, in this order (about 20 minutes in total on this Mac, plus downloads):

```bash
scripts/xcode27.sh apply
```

The script cannot edit the current `submodules/telegram-ios/submodules/TelegramCore/Package.swift`. By hand, change `["-warnings-as-errors"]` there to `["-warnings-as-errors", "-Wwarning", "ImplicitStrongCapture"]`.

```bash
PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH" CMAKE_POLICY_VERSION_MINIMUM=3.5 CARGO_PROFILE_RELEASE_STRIP=none sh scripts/configure_frameworks.sh
```

`CARGO_PROFILE_RELEASE_STRIP=none` is required on macOS 27: otherwise Rust 1.96.1 produces macro libraries that the system refuses to load (`mis-aligned LINKEDIT string pool`), and the wallet engine fails with `can't find crate for zeroize_derive`. The message `names[*]: unbound variable` from `generate-swiftpm.sh` is harmless.

The app:

```bash
PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH" CARGO_PROFILE_RELEASE_STRIP=none xcodebuild -workspace Telegram-Mac.xcworkspace -scheme Telegram -configuration Debug -destination 'platform=macOS,arch=arm64' -skipPackagePluginValidation -skipMacroValidation MACOSX_DEPLOYMENT_TARGET=12.0 build | grep -E "error:|BUILD"
```

Never save or paste the full log: Xcode prints the API ID and hash in it. For tests start the app with `TG_ISOLATED_PROFILE=<name>`, so the user's own session is not touched.

## Baseline, 2026-12-28 (Debug, arm64)

| Measure | Signed in to the user's account | Sign-in screen, no account |
|---|---|---|
| Time until the window is on screen | 0.62 to 0.69 s; 1.38 s on the first launch | 1.00 to 1.62 s |
| Memory (`footprint`) 10 s after launch | 115 to 119 MB | 75 to 81 MB |
| Peak memory in those 10 s | 135 to 140 MB | 75 to 84 MB |

Four launches each. The signed-in runs were on an idle Mac, the sign-in runs shortly after a build, so their times are slightly high. S3 is compared with the signed-in column. The time is until the window appears, not until the chat list is loaded. The first full build of the unchanged Telegram took 573 s.

## Known limits
- Only Debug was built. Release was not tried: its entitlements (keychain groups, maps, associated domains) probably need our identifiers registered in the user's Apple account.
- The Dictator bridge in `tools/agent-harness` still names Telegram's app group. Dictator is not installed on this Mac, so nothing uses it.
- Texts inside the app still say "Telegram" where they mean the service, and the sign-in screen shows its logo.

## Done
- Fork cloned with submodules; `upstream` points to `TelegramMessenger/telegram-macos`, pushing to it is disabled.
- All `[?]` items from the handoff checked, see below.
- [ANALYSIS.md](ANALYSIS.md), [PLAN.md](PLAN.md), [DECISIONS.md](DECISIONS.md), [HOOKS.md](HOOKS.md).

## Answers to the handoff's open questions

| Question | Answer |
|---|---|
| Which repository is official? | `TelegramMessenger/telegram-macos`. `macosswift/telegram` redirects to it, `overtake/TelegramSwift` no longer exists. Our fork comes from the right one |
| Is the core shared with iOS? | Yes, submodule `TelegramMessenger/Telegram-iOS`, tag `release-13.5`, plus Telegram's patch `scripts/telegram-ios-macos.patch` |
| Where are edits and deletions handled? | Four functions, listed in PLAN.md, S3 |
| Novagram's `NOVAGRAM_HOOKS.md` and `fork-patches/`? | Not found. The repository is now `Novagramorg/novagram-macos` and its top level has neither |
| Claude CLI flags? | Confirmed, see PLAN.md, S7 |
| Uzbek speech recognition quality? | Not tested. N11 is not planned |

## The Mac
Mac16,8, Apple M4 Pro, 24 GB memory, macOS 27.2.1, Xcode 27.2, about 43 GB free after the build. Installed in S1: git-lfs, cmake, ninja, meson, nasm, yasm, automake, zlib, Rust (rustup, shell profiles not changed), Xcode's Metal toolchain. `openssl@1.1` no longer exists in Homebrew and no build script uses it. The build also downloaded its own pinned Lean toolchain to `~/Library/Caches/TelegramBuild`.

## Needed from the user
- A second Telegram account for the postponed S1 test and for the manual tests of S3.

Already received: API ID and hash in `Telegram-Mac/Secrets.xcconfig` (format checked, never print them), the app name, permission to install the tools.
