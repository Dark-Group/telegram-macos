# Decisions

## Made by the user (from the handoff)
- Base: Telegram for macOS source code, now the fork `Dark-Group/telegram-macos`.
- The assistant never sends anything. It reads and suggests.
- Deleted and edited messages are saved locally.
- Light design close to Telegram, variant A. No new design system.
- iOS is wanted too.
- Telegram updates are merged into our code.
- Work goes in stages, each in its own session.

## Approved by the user on 2026-12-28, together with the plan

| # | Proposal | Why |
|---|---|---|
| O1 | Archive and rules first, AI only after a week of use | No AI is needed for the main problem, and consent is a barrier |
| O2 | First version: F1, F2, F3, F8 without AI, F10, N1, N3, N5 | Smallest complete product, S1 to S6 |
| O3 | Drop F7 and N9 for now | Telegram has AI Editor; the unanswered list replaces the digest |
| O4 | Add P1 to P5 from ANALYSIS.md | Small, local, no AI |
| O5 | Archive private chats, basic groups and supergroups, not channels | Deals happen there |
| O6 | Save deletions of messages from both sides, edits of incoming messages only | The other person can also delete the user's messages |
| O7 | Say "deleted", not "deleted by Sardor" | Telegram does not report who deleted |
| O8 | Change the core with our own patch file | Telegram uses the same method; no fork of Telegram-iOS |
| O9 | `master` mirrors Telegram, `main` is ours | Clean merges |
| O10 | Documents live in `docs/assistant/` | No conflicts with Telegram's `docs/` |

## Other answers from the user, 2026-12-28
- App name: **Messenger**. Meta has an app with the same name, so if the app is ever shared, choose another one. Use a bundle ID of our own, so both can be installed.
- S1 may install git-lfs, cmake, ninja, meson, nasm, yasm, automake, libtool, openssl@1.1 and zlib with Homebrew, Rust with rustup, and Xcode's Metal toolchain.
- There is no second Telegram account yet.
- Signing: only the user's personal Apple team (`9W387AQB47`). Never use another team from the keychain.
- Never store the user's name, email or other personal details in the project: not in files, commit authors or pull requests. The repository is public. Commit with `git -c user.name="Dark Group" -c user.email="dark-group@users.noreply.github.com" commit`.
- The test with a second account is postponed: it is done when the user gets one, or at the end, after all stages are built. The stages before it do not wait.

## Made during S1, 2026-12-28

| Decision | Why |
|---|---|
| Bundle ID `org.darkgroup.messenger` | Neutral, matches the GitHub organisation, differs from Telegram and Meta |
| Debug build for now | Release probably needs our identifiers registered in the user's Apple account; ask first |
| `tg://` links stay with the official Telegram | Telegram's code takes them over at every launch, which would break the official app's links |
| No crash report card | It would send our crash reports to Telegram's bot |
| Telegram's usage analytics left as it is | Telegram's own code turns it off at launch (`Analytics.shared.isEnabled = false`); no code imports Firebase or AppCenter. A few Premium screen events still go to Telegram's servers |
| Loom add-on catalog left on | It checks updates only for installed add-ons and does not replace the app |
| Telegram's name and logo stay inside the sign-in screen | The user signs in to a Telegram account there. Change them before sharing the app |
| `openssl@1.1` not installed | Homebrew removed it, and no build script uses it |

## Lock screen (L1 to L3), 2026-12-28

Chosen by the user:

| # | Decision |
|---|---|
| K1 | The lock opens with the finger **and** the face together |
| K2 | Presence is checked from time to time. The camera is never on all the time |
| K3 | Messenger is blurred when it loses focus, and one face check removes the blur |
| K10 | Lid closed, so no camera: the finger alone opens the lock. An open lid with a covered or dark camera still needs the long passcode |
| K11 | "Log Out and Erase" on the lock screen stays as in stock Telegram, without a finger or passcode. Accepted risk: anyone at the Mac can erase the archive and the secret chats of Messenger. The Telegram account, cloud chats and the official app are not affected |
| K12 | Order: L1, then L2 and L3 at once, before S2 and the archive |
| K13 | The lock never asks for the finger by itself, not after locking and not after the Mac wakes up. The user asks for it with the button or with the Return key in the empty passcode field. Applied to the lock at launch as well |

Proposed with the plan and shown to the user, who can still change them:

| # | Proposal | Why |
|---|---|---|
| K4 | L1 (finger only) is built first and is useful alone | It closes the Mac password hole with little code |
| K5 | A face alone removes only the blur, never the lock | A good video can fool an ordinary camera |
| K6 | A blur turns into a lock after 15 minutes | Limits what a fooled camera gives away |
| K7 | Check every 60 s, and after 20 s without mouse or keyboard | A compromise between speed and the camera light |
| K8 | Another person next to the user does not blur | Otherwise it would blur all day at work |
| K9 | No Apple Watch | One more device that opens the archive |

Still needed from the user: consent to download the two face models at the start of L2, and a new Mac password.

## Made during L1, 2026-12-28

| Decision | Why |
|---|---|
| The passcode copy is a file `passcode-touch-id` in the profile folder. Every save makes a new Secure Enclave key | Nothing in the file is trusted for the next save, so a swapped file cannot leak a new passcode |
| The mode (off, finger only, Mac password allowed) and the counter of wrong passcodes are in Telegram's encrypted account settings, not in a file or `defaults` | Otherwise one Terminal command would allow the Mac password again or reset the counter |
| Touch ID that was on before L1 counts as off until it is turned on again | It was turned on without the passcode |
| Turning Touch ID on: first the finger reads the new copy back, only then the passcode changes | Cancel leaves everything as it was, and there is no state in which only the finger works |
| After a changed fingerprint the lock asks for the passcode and saves a new copy, with a warning to check the list of fingerprints first | The new copy accepts every finger registered at that moment, also one added by somebody else |
| The waiting time counts from the start of the Mac, not by its clock, and begins again after a restart | The clock can be changed by anyone who knows the Mac password |
| The finger works during the waiting time | macOS limits wrong fingers itself |
| Saving and deleting is done in `PasscodeLoomLibrary`, not in `PasscodeUIHooksInstall` as the plan says | Every passcode change already goes through that one place |
