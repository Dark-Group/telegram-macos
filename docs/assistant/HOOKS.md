# Hooks: every change in Telegram's files

Each change is marked `// ASSISTANT-HOOK` in the code. Check this list after every Telegram update.

## Installed

| Stage | File | Change |
|---|---|---|
| S0 | `.gitignore` | One line: ignore `Telegram-Mac/Secrets.xcconfig` |
| S1 | `CLAUDE.md` | One line: our rules win over `AGENTS.md` |
| S1 | `Telegram.xcodeproj/project.pbxproj` | Bundle IDs, team, `PRODUCT_NAME = Messenger`, `PRODUCT_MODULE_NAME = Telegram` (the menu and code still refer to the module `Telegram`) |
| S1 | `Telegram-Mac/Telegram-Mac.entitlements`, `Telegram-Mac/Telegram-Sandbox.entitlements`, `TelegramShare/TelegramShare.entitlements` | Our app groups and keychain groups |
| S1 | `Telegram-Mac/common.xcconfig` | Our icon; includes `Secrets.xcconfig` (the build stops if the file is missing) |
| S1 | `Telegram-Mac/Debug.xcconfig`, `Telegram-Mac/Release.xcconfig` | Empty `SFEED_URL`: no Sparkle feed |
| S1 | `Telegram-Mac/Info.plist`, `TelegramShare/Info.plist` | `ASSISTANT_API_ID`, `ASSISTANT_API_HASH`; share extension is called Messenger |
| S1 | `Telegram-Mac/AppIconMessenger.icon` | New: our icon in layers, used by macOS 26 and later (light, dark, tinted, clear) |
| S1 | `Telegram-Mac/Assets.xcassets/AppIconMessenger.appiconset` | New: the same icon as PNG files for older macOS |
| S1 | `Telegram.xcodeproj/project.pbxproj` | Four lines that add `AppIconMessenger.icon` |
| S1 | `packages/ApiCredentials/Sources/ApiCredentials/Configuration.swift` | Two new keys |
| S1 | `packages/ApiCredentials/Sources/ApiCredentials/Config.swift` | API ID and hash from `Info.plist`, stop with a message if missing; our bundle ID and team; own keychain scope in Release, so we never share items with the official app |
| S1 | `packages/TelegramUtils/Sources/TelegramUtils/System.swift` | `appName` (window title, alerts) |
| S1 | `Telegram-Mac/app/MMMenuItem.swift`, `Telegram-Mac/Base.lproj/MainMenu.xib` | Menu items and window title say Messenger |
| S1 | `packages/LoomCompilerXPC/Sources/LoomCompilerXPC/LoomCompilerXPCProtocol.swift`, `packages/LoomPlugins/Sources/LoomPlugins/PluginDeveloperVerifier.swift`, `Telegram-Mac/packages-integration/hooks/WidgetEngineInstall.swift` | Names of our helper services |
| S1 | `Telegram-Mac/app/main.swift` | Name of the test profile settings |
| S1 | `Telegram-Mac/app/AppDelegate.swift` | Do not take `tg://` links from the official Telegram at launch |
| S1 | `Telegram-Mac/updater/AppUpdateViewController.swift` | App updates off |
| S1 | `Telegram-Mac/packages-integration/hooks/LoomUpdatesInstall.swift` | Loom screen updates off |
| S1 | `Telegram-Mac/packages-integration/hooks/ChatListUIHooksInstall.swift` | No card that offers to send crash reports to Telegram's bot |
| L1 | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeLock.swift` | `callTouchId` asks for a finger only, and only on the button or the Return key; Telegram's own code stays as `callTouchIdAllowingMacPassword` and runs only when the user allowed the Mac password |
| L1 | `.../ColdStartLock.swift`, `.../ColdStartLockLoomLibrary.swift` | Touch ID at launch; new `accountManager` argument |
| L1 | `.../ColdStartLockModel.swift`, `.../ColdStartLockLoomBridge.swift`, `Loom/passcode.coldstart.loom` | Check before a typed passcode, notice and waiting time |
| L1 | `.../PasscodeLoomLibrary.swift`, `.../PasscodeControllers.swift`, `.../PasscodeCredentialHooks.swift`, `Loom/settings.passcode.loom` | Two new modes: Touch ID, Mac password; saves and deletes the passcode copy |
| L1 | `.../PasscodeSettingsLoomLibrary.swift`, `Loom/settings.passcode_settings.loom` | Switches; `setTouchId` became `turnOffTouchId` |
| L1 | `Telegram-Mac/app/AppDelegate.swift` | One argument: the lock at launch gets the account manager |
| L1 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | Descriptions of the changed functions |
| L1 | `packages/LoomTelegram/Tests/LoomTelegramTests/Passcode*FlowTests.swift` | Tests of the above |
| L1 | `Telegram-Mac/en.lproj/Localizable.strings` | 16 new keys at the end; `Strings+PasscodeUI.swift` is generated |
| L2 | `.gitignore` | Model weights and the numbers of the face check are never committed |
| L2 | `Telegram-Mac/Info.plist` | Camera text also names the face check; hand gestures start no camera effects by default |
| L2 | `packages/PasscodeUI/Package.swift`, `tools/lint-deps.allow.json` | Dependency on our package `FaceCheck` |
| L2 | `.../PasscodeControllers.swift`, `.../PasscodeLoomLibrary.swift`, `Loom/settings.passcode.loom` | Mode `face`: passcode and finger before the face is saved |
| L2 | `.../PasscodeSettingsLoomLibrary.swift`, `.../PasscodeLoomScreens.swift`, `Loom/settings.passcode_settings.loom` | Two rows and two screens, only with `MESSENGER_FACE_TEST=1` |
| L2 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json`, `TelegramLibraryAccessors.swift` | Library `faceCheck`, action `passcodeSettings.openFaceTest` |
| L2 | `packages/LoomTelegram/Tests/LoomTelegramTests/PasscodeSettingsFlowTests.swift` | Test of the rows |
| L2 | `Telegram-Mac/en.lproj/Localizable.strings` | New keys at the end; `Strings+PasscodeUI.swift` is generated |
| L3 | `Telegram-Mac/app/main.swift` | One line: `installPrivacyShield()` |
| L3 | `Telegram-Mac/app/AppDelegate.swift` | Four lines: the launch lock gets the account manager when it is needed, not the one from before a failed start |
| L3 | `packages/PasscodeUI/Sources/PasscodeUI/ColdStartLock.swift`, `ColdStartLockLoomLibrary.swift` | The launch lock tries a passcode only after the face or the second key |
| L3 | `Telegram.xcodeproj/project.pbxproj` | Four lines that add `PrivacyShieldInstall.swift` |
| L3 | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeLock.swift` | The point where the lock opens waits for the face |
| L3 | `.../ColdStartLockModel.swift`, `.../ColdStartLockLoomBridge.swift`, `Loom/passcode.coldstart.loom` | The face step on both lock screens, three new notices, "Check My Face Again" |
| L3 | `.../PasscodeControllers.swift`, `.../PasscodeLoomLibrary.swift`, `Loom/settings.passcode.loom` | Mode `face` works without Touch ID and asks for a long passcode; new mode `faceChange`; turning the passcode off turns the face check off |
| L3 | `.../PasscodeSettingsLoomLibrary.swift`, `.../PasscodeLoomScreens.swift`, `Loom/settings.passcode_settings.loom` | Switch, rows and history of the face check |
| L3 | `packages/PasscodeUI/Package.swift` | `FaceCheck` for the tests |
| L3 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json`, `TelegramLibraryAccessors.swift` | Libraries `faceHistory` and `privacyShield`, new actions |
| L3 | `packages/LoomTelegram/Tests/LoomTelegramTests/PasscodeLockFlowTests.swift`, `PasscodeSettingsFlowTests.swift` | Tests of the above |
| L3 | `Telegram-Mac/en.lproj/Localizable.strings` | New keys at the end, two keys of L2 removed; `Strings+PasscodeUI.swift` is generated |

New files of ours in `packages/PasscodeUI/Sources/PasscodeUI/`: `BiometricPasscodeVault.swift`, `BiometricUnlock.swift`, `StrictTouchId.swift`, `PasscodeGuardSettings.swift`, and since L2 `FaceCheckLoomLibrary.swift`, `Loom/settings.face.loom`, `Loom/settings.face_test.loom`, and since L3 `FaceGuard.swift`, `FaceSettings.swift`, `FaceWatch.swift`, `FaceHistoryLoomLibrary.swift`, `UnlockRule.swift`, `PrivacyShield.swift`, `PrivacyCover.swift`, `Loom/passcode.shield.loom`, `Loom/settings.face_history.loom`. New in the app: `Telegram-Mac/packages-integration/hooks/PrivacyShieldInstall.swift`. New package: `packages/FaceCheck` (no Telegram imports). New scripts: `scripts/face-model.sh`, `scripts/face-model/`. New test: `FaceCheckFlowTests.swift`. Shared data key 1001 in the account manager belongs to us; check that Telegram does not start using it.

The project file, menu file, entitlements and `Info.plist` files cannot keep the marker, so this list is their only record.

## Local only, never commit
- `scripts/xcode27.sh apply` changes the deployment target in the project files, `packages/CallVideoLayer/Package.swift`, `packages/DustLayer/Package.swift` and files inside submodules. Run `scripts/xcode27.sh revert` before staging. It reports `TelegramCore/Package.swift` as "restore by hand"; that file is inside a submodule and is not committed.
- `scripts/prepare-telegram-ios.sh` patches `submodules/telegram-ios`.

## Planned

| Stage | File | Change | Upstream commits to the file in 90 days |
|---|---|---|---|
| S2 | `Telegram-Mac/app/main.swift` | One line: install our hooks | 7 |
| S2 | `Telegram.xcodeproj/project.pbxproj` | Link our packages | 8 |
| S3 | `scripts/prepare-telegram-ios.sh` | Apply and reverse our core patch | 3 |
| S3 | `TelegramCore/.../StateReplay+Messages.swift` (patch) | Three insertions | 9 |
| S3 | `TelegramCore/.../StoredMessageConfirmation.swift` (patch) | One insertion | 5 |
| S5 | `packages/ChatUI/.../ChatController.swift` | Merge archived messages into the list | **42**, the most likely conflict |
| S6 | `Telegram-Mac/packages-integration/hooks/LoomPluginsInstall.swift` | One line at the end of `refreshHooks()` | 3 |
| S8 | `packages/ChatUI/.../ChatInputView.swift` | Show the strip without `/` | 13 |

## Merging a Telegram update
Filled in after the rehearsal in S2. New Telegram targets arrive with Telegram's identifiers, so after a merge this must print nothing:

```bash
grep -nE 'ru\.keepcoder|6N38VWS5BX' Telegram.xcodeproj/project.pbxproj Telegram-Mac/*.entitlements TelegramShare/*.entitlements packages/ApiCredentials/Sources/ApiCredentials/Config.swift
```
