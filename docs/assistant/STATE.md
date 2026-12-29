# State

Updated: 2026-12-29

**Now:** L2 (face check) is built on the branch `l2-face-check` and measured. The user accepted it with the exceptions in the table. Nothing in Messenger uses the face yet.

L1 (Touch ID without the Mac password) is closed: on 2026-12-29 Messenger opened with a finger alone after a restart of the Mac. S1 is merged; only its test with a second account is left, postponed by the user.

**Next:** L3, then S2.

## L2: what is measured

| What | Target | Result |
|---|---|---|
| Two different people taken for one | at most 1 in 10,000 | about 1 in 318,000 (LFW, 16.5 million pairs) |
| Strangers against the user's face | none | none of 13,231 photos |
| Relatives | none | none of 20 tries, one person |
| User refused, by day | at most 5% | quick 0 of 30, full 0 of 30 |
| Phone in front of the face, live | none | 0 of 27 |
| Phone attacks on recordings, simulated | none | 0 of 2,115 full, 0 of 705 quick (three recordings of one phone) |
| Time, full / quick | 4 s / 1.5 s | 2.1 s / 1.2 s |
| Memory during and after the check | at most 100 MB more, then back | not met: short peaks of about 350 MB more when the camera starts, 60 MB more 15 s after a long series. Accepted by the user |
| Evening with the final version, lamp or window behind, glasses, printed photo, tablet or laptop, real virtual camera | see PLAN.md | not tested |

Tests: `swift test` in `packages/FaceCheck` 28 of 28, in `packages/PasscodeUI` 60 of 60; screen tests of the lock and the face check 43 of 43 (run from a temporary package, see Known limits).

How to run it:

```bash
scripts/face-model.sh
```

Then start the app with `TG_ISOLATED_PROFILE=<name>`, `TG_OFFLINE_SEED=<any folder>` and `MESSENGER_FACE_TEST=1`. Set a passcode, turn Touch ID on, then Settings > Privacy > Passcode Lock > Face Check. The test screen writes `face-check-log.jsonl` into the profile folder: numbers only, never pictures. `FaceLab` in `packages/FaceCheck` turns a recording into numbers (`measure`), starts every check at every quarter of a second of it (`simulate`), repeats saved decisions with other limits (`replay`), compares the saved face with strangers (`strangers`) and shows memory and time (`memory`). `scripts/face-model/train_live.py` fits the last layer of the liveness model to the camera.

## L1: what is tested

| Test | Result |
|---|---|
| Unit tests: vault with a software key, delays, lock screen after 5 errors (`swift test` in `packages/PasscodeUI`) | 60 of 60 passed |
| Screen tests: `PasscodeLockFlowTests`, `PasscodeSettingsFlowTests`, `PasscodeFlowTests`, `ColdStartLockFlowTests`, `TelegramLibraryCatalogTests` | 40 of 40 passed |

Manual tests, in the test profile `l1test` with the offline account first:

| Test | Result |
|---|---|
| Turn Touch ID on: the finger reads the saved passcode back | works: the staged copy was read, compared and put in place |
| Cancel while turning it on changes nothing | passed: no copy left, the old passcode still opens the app |
| The switch "Allow the Mac password" on and off again | passed: the system log shows the Mac password prompt (policy 2) only while the switch was on; after it, finger only (policy 1), asked once |
| No "Use Password" button and no Apple Watch in any dialog of the lock | passed for the dialog that turns Touch ID on and for the lock (Cmd+L); Apple Watch not tested |
| Unlock with a finger alone (Cmd+L, Cancel, then the button) | passed, one touch |
| Launch with a finger alone | passed: the system log shows a match by the sensor, and the lock opened 0.3 s later |
| Cancel, a wrong finger, 5 wrong fingers: the passcode field works | passed, the passcode opened the app after macOS had locked Touch ID; found and fixed: after a failure the prompt appeared a second time by itself |
| A finger added in System Settings does not open the app | passed: after the second fingerprint was added the key refused (`CryptoTokenKit -3`, unable to compute shared secret), the app asked for the passcode and saved a new copy only after it |
| Return in the empty passcode field asks for the finger; nothing is asked by itself (K13, changed after the tests above) | passed in the user's own Messenger, at launch and after Cmd+L |
| Restart of the app | passed |
| Restart of the Mac | passed on 2026-12-29: Messenger opened with a finger alone |
| Passcode changed | changed while macOS had Touch ID locked: the old copy was deleted, the new passcode was asked once and saved again; after Touch ID was unlocked the finger opened the app with the new passcode. The change with a working sensor was not tried by hand |
| A fingerprint removed in System Settings | passed: the key refused the remaining finger too, the app asked for the passcode |
| Passcode turned off | passed: the saved copy was deleted |
| Waiting time after 5 wrong passcodes | unit tests only, not tried by hand |
| No sensor (lid closed) | passed: only the passcode opened the app, no Mac password, and the finger worked again with the lid open. Found: macOS reports a closed lid as "cancelled by the system" (`LAError -4`), so no explanation was shown; fixed, the message is not checked by hand yet |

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

Tests that need an account but no network: add `TG_OFFLINE_SEED=<any folder>` to `TG_ISOLATED_PROFILE=<name>`. A Debug build then creates a made-up account with a few messages and stays offline.

## Baseline, 2026-12-28 (Debug, arm64)

| Measure | Signed in to the user's account | Sign-in screen, no account |
|---|---|---|
| Time until the window is on screen | 0.62 to 0.69 s; 1.38 s on the first launch | 1.00 to 1.62 s |
| Memory (`footprint`) 10 s after launch | 115 to 119 MB | 75 to 81 MB |
| Peak memory in those 10 s | 135 to 140 MB | 75 to 84 MB |

Four launches each. The signed-in runs were on an idle Mac, the sign-in runs shortly after a build, so their times are slightly high. S3 is compared with the signed-in column. The time is until the window appears, not until the chat list is loaded. The first full build of the unchanged Telegram took 573 s.

## Known limits
- `LoomTelegramUITests` does not compile in Telegram's own code (`RevealThinkingTests.swift` uses `TextBox.revealPath`, which the pinned Loom does not have), so `swift test` in `packages/LoomTelegram` fails. The lock tests were run from a temporary package that contains only them. `tools/tests/passcode-integration/run.py` is outdated too: it looks for code that `AppDelegate.swift` no longer has.
- The share extension has its own passcode field, without the waiting time after wrong passcodes.
- A bot's mini app can save a token whose dialog accepts the Mac password (`.userPresence` in `WebAppBiometricTokenStore.swift`). It does not open Messenger.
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
