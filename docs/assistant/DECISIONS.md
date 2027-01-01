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
| K2 | Presence is checked from time to time. The camera is never on all the time. **Changed by K24:** also while another app is in focus |
| K3 | Messenger is blurred when it loses focus, and one face check removes the blur. **Replaced by K23**, the choice "Blur at Once" keeps it |
| K10 | Lid closed, so no camera: the finger alone opens the lock. An open lid with a covered or dark camera still needs the long passcode |
| K11 | "Log Out and Erase" on the lock screen stays as in stock Telegram, without a finger or passcode. Accepted risk: anyone at the Mac can erase the archive and the secret chats of Messenger. The Telegram account, cloud chats and the official app are not affected |
| K12 | Order: L1, then L2 and L3 at once, before S2 and the archive |
| K13 | The lock never asks for the finger by itself, not after locking and not after the Mac wakes up. The user asks for it with the button or with the Return key in the empty passcode field. Applied to the lock at launch as well |

Chosen by the user on 2026-12-29, for L3:

| # | Decision |
|---|---|
| K14 | When a passcode is set, the face check appears next to Touch ID in the settings. Each has its own switch, and either can be on without the other |
| K15 | If the face check is on, the lock asks for the face **together with** Touch ID or the passcode. The face alone never opens the lock |
| K16 | While Messenger is in use and not locked yet: when the user is away or another person is there, the window is blurred and asks for the face only. When the time for the lock comes, it locks, and then K15 applies |
| K17 | Two of three: finger, face, passcode. The face alone never counts. If the face can't be checked (camera covered or broken, no models, 3 failed tries), the lock needs the finger **and** the passcode. This replaces the second half of K10. Lid closed: one key is enough. Without Touch ID the passcode alone opens in that case, and the settings say so |
| K18 | In the dark the screen turns white and lights the face, for the lock and for the blur, never for the presence checks. The light is only a lamp, not a protection against pictures |
| K19 | Every attempt to open Messenger, every stranger or fake seen while it is open, and every presence look that blurred the window, is saved with a picture and the result in a history that the user can look through. Kept for 7 days by default, the user can choose 1, 3, 7, 14 or 30. This changes the rule of L2 that pictures are never saved |

Chosen by the user on 2026-12-30, for L3b:

| # | Decision |
|---|---|
| K20 | The lock asks for one look and for no head movement. A switch "Also ask to turn the head", off at first, brings back the check of L3 |
| K21 | One attempt lasts up to 10 seconds and goes on by itself. Only a stranger or a fake is a miss. A face that is not seen or not clear for 10 seconds counts as "can't be checked", so K17 asks for the other key, or the user presses "Check My Face Again" |
| K22 | The camera starts together with the question for the finger. What it saw is told only after the right finger. A wrong passcode still never starts the camera |

Chosen by the user on 2026-12-30, for L4:

| # | Decision |
|---|---|
| K23 | When Messenger is not in focus, it looks first and is blurred only when nobody or only a stranger is there. A camera that is covered, broken, dark or used by another app, a closed lid and a call in Messenger blur at once, as before |
| K24 | While another app is in focus, a look comes at the change of focus (unless the user was seen less than 15 s ago), every 60 s, after 20 s without input and at the first input after that. While no window of Messenger can be seen there is no camera at all; after the interval the window is covered quietly, and the quick check opens it when it is seen again |
| K25 | After a stranger the blur turns into a lock after one minute instead of 15. A look every 20 s searches for the user in that minute. If it finds them, the usual time counts again, but the window stays blurred until it is clicked |
| K26 | The setting "When Messenger Is Not in Focus" has three choices: look first (new default), blur at once, don't blur. A weaker choice asks for the finger or the passcode. The old "on" became "look first" without a question, the old "off" stays off |
| K27 | A turned face while mouse or keyboard are in use (second monitor): a look every 20 s, blurred after 3 minutes in a row without a sure look at the user |

Accepted by the user on 2026-12-30 with the plan for protected chats (P1, part A):

| # | Decision |
|---|---|
| K28 | Telegram's hidden spaces with a phrase stay as they are. Next to them there is one space of ours, "Protected Chats", that opens from the menu above the chat list with the check of the lock (K15, K17). The door is visible on purpose; whoever needs "nobody may even know" uses the phrase |
| K29 | One check opens all protected chats. They close after 5 minutes without input in Messenger (choice: 1, 5, 15) and at once with Cmd+L, the lock, sleep, the blur and "Lock Protected Chats". The blur now closes the phrase spaces too, because the face alone takes the blur off (K5) |
| K30 | Putting a chat back in the list, a longer time and switching off ask for the check again, also while the chats are open. Protecting a chat and a shorter time do not |
| K31 | A call from a closed protected chat is neither shown nor declined on this Mac, so the phone goes on ringing. Calls of the phrase spaces are still declined, as Telegram made it |
| K32 | Deleted messages of protected chats are not saved, as for every hidden chat since S3 |
| K33 | Without a passcode in Messenger a chat can't be protected; the app leads to setting one. If the passcode is turned off later, a question names the number of protected chats: they stay out of the list, but the door then opens without a check. Turning it off needs the full check first |
| K34 | Two levels in one feature: *locked* stays in the list with its messages covered, *out of the list* is part A. A chat has one level at a time. The menu "Protect This Chat" shows three choices with a mark at the current one |
| K35 | A locked row keeps name, photo, time, the mute sign and the number of new messages. Text, sender, pictures, draft, topics, ticks, mentions, reactions, "typing", the online dot, the ring of stories and the button of a mini app are gone. Always, also while the chats are open: the list is what others see |
| K36 | A click on the row asks for the check at once. A link, a notification, the arrow keys and everything else show the page "This chat is locked", which waits for Return or a click on "Open" (K13) |
| K37 | The profile of a locked chat is behind the same page: it shows the shared media |
| K38 | The time without input counts only while a protected chat is on the screen (in the main window or a window of its own), our space is open or the settings page is shown. Working in other chats does not keep locked chats open. Changes the wording of K29 |
| K39 | Notifications of a locked chat: "Messenger", "You have a new message", no name, photo or answer field, also for reactions, stories and answers in "Replies", also while the chats are open. A click on one from a topic opens the chat, not the topic, because its name is no longer stored with the notification |
| K40 | Taking the lock off and going from "out of the list" to "locked" need the full check, also while the chats are open. Locking, and going from "locked" to "out of the list", need none |
| K41 | A community itself can't be locked, only the chats in it |
| K42 | While the protected chats are closed, nothing of a message of a locked chat is shown outside that chat. While they are open everything is as in Telegram, except the row in the list (K35) and notifications (K39) |
| K43 | In lists of messages from many chats (search, hashtags, downloads, music) the messages of closed chats are missing, without a sign that something was left out. The chat itself is found by its name |
| K44 | Where a single message stands for a chat (a quote in another chat, the panel for a reply or an unsent forward, a community, the personal channel in a profile) the name of the chat stays and the text is replaced by the signs of a spoiler |
| K45 | "Unanswered", reminders and the calendar keep their row with name and time and say "Message in a locked chat". The user's own note of a reminder is covered as well: it often repeats the message |
| K46 | An answer in "Replies" belongs to the chat it was written in: it is covered in the row of "Replies" and missing in that chat while its source is closed |
| K47 | A message can be scheduled for a locked chat without the check. It is then not compared with the cards and sums of that chat, because the question would show them |
| K48 | Stories of a locked person open only after the same check, from every way in: the bar above the list, the ring of a photo, a link, a notification, a profile, a story found by its hashtag. They are not marked as seen before the check, are left out when somebody swipes from person to person, and the viewer closes with the chats. Chosen by the user on 2026-12-31 |
| K49 | Programs never get messages of a protected chat, also not while the user has it open: agents and Telegram's AI assistant, Siri and Shortcuts, plugins, pictures of the screen. Whoever opens a chat reads it themself; a program would read it in the same minutes and could send it to a model on the internet. Default of part D, told to the user, who can turn it around |
| K50 | For a program a locked chat does not exist: it gets the same answer as for a chat it does not know. So an agent, Siri or a Shortcut can't open it or write to it either. Its name can still stand in lists of people that Telegram's tools make without asking (contacts, storage by chat, readers of a message, authors of stories, the current call), and it counts in the number of unread messages |
| K51 | K49 and K50 hold for both levels. The phrase spaces of Telegram stay as Telegram made them |
| K52 | The assistant also gets nothing when the user drops it on a message, selects messages for it, shares them with it or runs a shortcut on them. Sharing says why. Copying, forwarding to another chat and saving a file remain possible, as copies the user makes |
| K53 | An export asks for the check before it begins: of a locked chat, of "Replies", and of the whole account as soon as chats are chosen and there is a locked one. Without the check nothing is exported. Once begun it goes on when the chats close |
| K54 | The storage page, News, topics of a forum in the quick switcher and when forwarding, quotes in the polls of a profile and in the log of the admins, and the picture of paid media in the Stars list follow K42: missing or covered while closed. A gift with a text and a wallet transfer with a comment ask first. From a person out of the list they are shown without the text, because a check would tell that there is something |

Proposed with the plan and shown to the user, who can still change them:

| # | Proposal | Why |
|---|---|---|
| K4 | L1 (finger only) is built first and is useful alone | It closes the Mac password hole with little code |
| K5 | A face alone removes only the blur, never the lock | A good video can fool an ordinary camera |
| K6 | A blur turns into a lock after 15 minutes. **Changed by K25:** after a stranger in one minute | Limits what a fooled camera gives away |
| K7 | Check every 60 s, and after 20 s without mouse or keyboard. **Changed by K24:** while another app is in focus also at the first input after such a pause | A compromise between speed and the camera light |
| K8 | Another person next to the user does not blur | Otherwise it would blur all day at work |
| K9 | No Apple Watch | One more device that opens the archive |

Still needed from the user: a new Mac password.

## Work app next to Messenger, 2026-12-28

Chosen by the user:
- The work app becomes a separate Mac app in its own project. It is not a module inside Messenger.
- Messenger gets only stage V1, after S6: a menu item that passes the text of one message to another app. The user types the name of that app in the settings, so this repository does not name it.
- No other stage waits for V1.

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

## Face check (L2), 2026-12-28 and 2026-12-29

Chosen by the user:
- The models of the user's own face recognition project instead of SFace. The recognition model stayed. Its liveness model was replaced after the measurements.
- 2026-12-29: no coloured light, at most one movement, and unlocking has to be fast. A better model has to tell a live face from a picture or a screen.
- 2026-12-29: memory stays as it is. The target of the plan (at most 100 MB more) is not met and stays marked so. No more work on it, and L2 does not wait for it.
- 2026-12-29: no tests with a lamp behind, with a printed photo, with a tablet or laptop and with a virtual camera. They stay marked "not tested".
- The recordings made for the tests are not kept: the user had them moved to the Trash on 2026-12-29. A new idea for the face check needs new recordings.

**Before Messenger is shared with anybody:** the recognition weights (InsightFace `w600k_r50`) are licensed for non-commercial research only. Switch to another model, for example SFace (Apache-2.0), or get a licence from InsightFace. Until then the weights stay on this Mac.

How the check works now: the camera sees a straight face for about half a second. In that time the recognition model compares it with the saved face, the liveness model looks at the face and its surroundings, and an object detector looks for a phone or a screen around the face. The quick check ends here. The full check then shows one arrow (left, right or up). A fake never sees an arrow.

| Decision | Why |
|---|---|
| No coloured light | By day the face does not reflect the screen: the full check refused the user 40 times out of 40. An attacker can always switch on a lamp, so the light could not be a required layer |
| One movement, and a wrong one ends the attempt | A recorded video moves in its own order. The price: a real mistake of the user also ends it |
| Liveness: the two models of Silent-Face-Anti-Spoofing (Apache-2.0) with a last layer fitted to this camera (`scripts/face-model/train_live.py`) | The first liveness model called a selfie on a phone live. Two other public models were compared and were worse. The fitted layer was better in every test on recordings it had not seen |
| The fitted layer (`live-head.json`) is not in git | It is made from pictures of the user. Without it the check uses the answers of the two models as they are |
| An object detector, D-FINE small (Apache-2.0), looks for a phone or screen around the face in every third frame | A phone held in front of the face at 40 to 60 cm fooled the liveness models: the pixels of the screen are not visible at that distance, but the phone is |
| The width of the body, the colours of the room and Apple's own picture labels are not used | They worked in one recording and failed in another |
| Models run on the processor only, outside the app bundle, in `~/Library/Application Support/org.darkgroup.messenger/FaceModels` | Small memory (30 MB for everything), and a build given to somebody else can never contain them |
| Faces are found with Apple's Vision; the nose tip is `noseCrest[3]` | No new dependency. The vectors agree with the original pipeline |
| The picture is cut with Core Graphics and scaled with VideoToolbox, not Core Image | Core Image keeps about 70 MB of graphics memory |
| When the face is lost or a second one appears, the check starts from the beginning within the same time | Nothing seen before counts, and a glance aside does not end the attempt |
| The face template is a file `face-template` in the profile folder, encrypted with a Secure Enclave key that needs no finger, and it names the recognition model | The quick check runs without a finger. After a model change the face must be learned again |
| Limits: match 0.5, liveness 0.5, phone 0.1 | From our own measurements |
| Hand gestures start no camera effects by default (`NSCameraReactionEffectGesturesEnabledDefault`) | Hearts over the picture would disturb the check. It also applies to calls; the user can turn it on in the menu bar |
| Both screens are hidden behind `MESSENGER_FACE_TEST=1` | Nothing uses the face before L3 |

### Without the movement (L3b), 2026-12-30

The history of the user's own Messenger, counts only: 34 checks at the lock, 19 opened, 5 with the face known but the movement not counted, 5 with the face in view for too short, 5 taken for a photo or screen. At the blur, without a movement, 77 of 85 opened.

| Decision | Why |
|---|---|
| A look of 0.8 s replaces the movement; the blur keeps 0.5 s | On the recordings, half a second let one of 1,809 simulated phone checks through, with an older version of the models. 0.8 s let none through. The limits for likeness, liveness and phones did not change |
| The head may be turned as far as at the blur (0.7 instead of 0.12) | Between 7% and 67% of the frames of the user were nearly straight, all others were thrown away |
| A face that is surely another one (likeness below 0.3 over 40 frames, about 2 s) ends the attempt | Otherwise a stranger would wait 10 seconds for the answer. Shorter would catch the user who looks down at the sensor first |
| At the lock only frames that match the user prove that the face is alive and that no phone is there | Found by the review: a live stranger could collect the proof and then hold up a photo of the user for three frames |
| Another face in the middle of a look starts it again | Nothing seen before counts |
| What the camera saw before the finger is valid for 10 seconds, and only for a sure answer (the user, a stranger, a fake) | A look that saw nothing is done again after the finger |
| A cancelled or wrong finger stops the camera and forgets the look. Only a stranger or a fake is saved in the history | The user's own cancelled tries are not interesting, somebody else's are |
| Before the finger nothing is shown: no hint, no result, no miss. In the dark the screen turns white, which tells only that it is dark | Whoever presses the button can switch on the camera, but must not learn whether a face or a picture would pass |
| A stranger or fake seen before the finger is a miss only when the right finger follows | Otherwise anybody could force the user to type the passcode |
| With the switch on, the camera waits for the finger, one attempt lasts 5 s and every failure is a miss | Exactly the check of L3 |

A look that says "fake" too early was tried with more patience (30 to 100 frames instead of 20). It knew the user better, but let up to 8 of the 1,809 phone checks through, so it stayed at 20. The lock looks again by itself, up to three times.

What gets weaker: a video of the user was the case the movement was made for. The models, the detector of phones and the longer look stand against it now, all tested with one phone. The finger or the passcode is still needed.

What stays uncertain:
- All 5 refusals "photo or screen" at the user's lock came from the liveness models, not from the detector of phones. The layer was fitted in few kinds of light. New recordings would be needed to fit it better
- The blur (quick check) still counted proof from frames that do not match, as in L3. Fixed in L4
- Somebody at the locked Mac can fill the history with cancelled tries and push out old entries (2,000 are kept). That takes more than an hour
- The liveness layer and the detector were tuned with one phone. Another phone, a tablet, a big screen or a printed photo may behave differently. The lock needs the finger anyway; the blur does not.
- Recordings are how new ideas are tested: record once, then `FaceLab measure` and `FaceLab simulate`. A model must be judged on a recording it has not seen.

Open for L3: a program that runs as the same macOS user can read the file `face-template` while the Mac is unlocked, and replace it with one of its own. While the Mac is locked the key refuses (seen: error -25308). The finger is still needed for the lock, but a face alone removes the blur. L3 should keep a digest of the template in Telegram's encrypted settings, as L1 does with the counter of wrong passcodes.

### Look first (L4), 2026-12-30

The history of the user's own Messenger before L4, counts only: 94 blurs with a face check in two days (23 on 2026-12-29 from 16:00, 71 on 2026-12-30 until 19:00), 86 of them opened at the first try, usually after 2.4 s including the start of the camera. So nearly every blur hit the user who was sitting there.

| Decision | Why |
|---|---|
| The quick check and the presence looks take the proof (live, no phone) only from frames that match the user, as the lock does since L3b | A live stranger could collect the proof and then hold up a photo of the user. With the old code the new test fails. The price on the kept recordings: 2 more of 777 checks of the user refused; no phone got through before or after |
| All rules are in `PresencePolicy`, without AppKit. The strict mode uses the code of L3 unchanged | Every row of the table has a test with a fake clock, and the tests of L3 run in the strict mode |
| Rules for a call, the lid and another app at the camera win over "seen less than 15 s ago" | The screen may be shared at that moment |
| The first input after a pause starts no look if the user was seen less than 15 s ago | Reading with short pauses would switch the camera on again and again |
| A look that was cut off (window hidden, click) is repeated or finished, also with "Check That I Am Here" switched off | Found by the review: otherwise a click or a window passing in front put the look off for up to the whole interval |
| At the change of focus the look starts with the next tick of the clock, within about a second | A window that covers Messenger is noticed first, so the camera is not switched on for nothing |
| Only a sure look at the user counts for the 15 s. A dark picture that was trusted in focus does not | Otherwise a covered camera would win a minute |
| A window that was hidden longer than the interval is covered before the camera looks, also after sleep | The timer does not run while the Mac sleeps |
| No white screen while another app is in front. In the dark the window is blurred and waits for the click | The light would cover the windows of the other app |
| A blur because of nobody or a stranger opens only after a click; a window that was covered while it could not be seen opens after the check, also without focus | In the second case nothing suspicious happened |
| "Another app uses the camera" is read from CoreMediaIO (`kCMIODevicePropertyDeviceIsRunningSomewhere`) for every camera, not only the built-in one, and not while or within 2 s after our own look | A call may use an external camera. It cannot tell our own use from another one, so our own is left out by time |
| The radius of the cover is `CallWindowTransition.windowCornerRadius` for windows with a title bar, that of the content for the others, 0 in full screen. The app hands it in through the hook | The value is already in the project. `PasscodeUI` needs no new dependency |
| "Probably by mistake" in the history: a look blurred the window and the user opened it within 30 s | Counts false blurs without storing anything new. Looks that see the user are still not saved, except in the minute after a stranger |
| Settings are stored in a new field; the old one is still written | An older build reads the settings, and an unknown value counts as the strict choice |

What gets weaker, accepted by the user: after walking away the chats can be read for about 30 s; Cmd+L closes them at once. The light of the camera comes on about once a minute while Messenger can be seen.

Known limits:
- The 30 s after walking away are the usual case, not the worst one: who leaves right after a look can be missed for the whole interval, so about 65 s with one minute and 5 minutes with the longest choice.
- A shared screen without a camera (a call with the picture off) is not noticed. The settings say: press Cmd+L first.
- An app that keeps a camera on all the time makes "look first" behave like "blur at once".
- A face turned away so far that no face is found counts as nobody, also while the user types.
- A Mac with the lid closed and without Touch ID covers nothing when the focus is lost, as in L3.

## Made during S2, 2026-12-29

| Decision | Why |
|---|---|
| The switch is `assistant.enabled` in `UserDefaults` and is off until it is turned on. There is no row in the settings yet | `AssistantKit` has no Telegram imports, so it cannot use Telegram's encrypted settings, and an empty module needs no row. S4 adds the first screen |
| When the switch is on, the hook only writes "AssistantKit is on" to the system log | It is the one way to see that the module is attached until S3 connects the archive. It uses `os_log`, because macOS hides the text of `NSLog` |
| An update is merged in a temporary worktree on a branch `merge/<date>` | The local Xcode 27 changes in the main folder would block the merge, and the conflicts need no submodules and no build |
| The strings file is merged with a command from HOOKS.md, not with a script or a git setting | It is five lines, used once per update |
| The key of the archive goes to the login Keychain, not to a file with a Secure Enclave key (proposal for S3) | Telegram keeps the key of its own database there in the same Debug build, and it was tested, see STATE.md. **Replaced in S3**, see below |

## Made during S3, 2026-12-29

| Decision | Why |
|---|---|
| The key of the archive is in Telegram's encrypted account settings (shared data key 1002), not in the login Keychain | See the comparison below |
| The archive is a file `assistant-archive/archive.db` in the profile folder | "Log Out and Erase" empties that whole folder, on both lock screens, so the archive goes with it |
| A file that the key does not open is renamed to `unreadable-…`, never deleted | A mistake with the key must not destroy the archive |
| SQLCipher is called from a small Objective-C class, `ArchiveDatabase` | The rule against unsafe code covers Swift, and in Swift binding a text needs `unsafeBitCast`. This way our Swift code has no unsafe construct and the rule needs no exception |
| `AssistantKit` depends on SQLCipher directly, recorded in `tools/lint-deps.baseline.json` | Taking it from `SharedCore` would bring all of Telegram into `AssistantKit`, and `swift test` would build it all |
| `AssistantKit` is a dynamic library | Linked into the app itself, its SQLite calls went to the system library of macOS, which another package of Telegram uses and which cannot encrypt. In a library of its own there is only SQLCipher |
| The archive refuses to open when SQLCipher does not answer | Then it can never be written without encryption by mistake |
| The format of the file is set for our connection (`cipher_plaintext_header_size = 0`) | Telegram changes this default for the whole process when it opens its own database. Without our setting the format depended on who came first, and an archive could become unreadable at the next launch. A test covers it |
| Two more places than the plan are covered: supergroups checked after a long absence | Otherwise deletions and edits made overnight in a busy group would be lost. Two lines |
| "Found missing" is stored apart from "deleted" | Telegram only did not find the message. It says nothing about who deleted it |
| Saved Messages are not archived | Nobody but the user can delete there |
| Service messages are not archived | "Ann joined the group" is not a promise |
| Private chats with copy protection are recognised by the settings of the chat | Telegram's own check covers only groups, channels and marked messages |
| When this Mac does not know the settings of a chat yet, it asks Telegram for them before saving, once per chat and launch, and waits at most 10 seconds. Without an answer the messages of this chat are not saved, those of other chats are | Somebody can write and delete before the chat was ever opened here, and the chat list does not say that a private chat is protected. It is the same request as opening the chat's profile |
| Chats linked to a hidden chat count as hidden: the group it was upgraded to, the discussion group of a channel, its direct messages | Telegram hides them as well |
| Copies of channel posts in a discussion group are not archived | They are the content of a broadcast channel |
| The settings of the chat, the hidden chats and the key are read after the message was copied, on our own queue, one batch after another | Telegram's transaction only copies, and versions keep their order |
| A damaged archive file is checked a second time, then set aside, and saving goes on in a new one. Files set aside are removed after the retention period, since S6c counted like that of a record | One bad page must not switch the archive off without a word |
| Edits are compared by text and by the identity of the media, not by formatting | Reactions, link previews, live locations, poll results and ticked checklist items also arrive as edits |
| Turning Telegram's messages into records is a file of its own, `AssistantArchiveMapping.swift`, and is tested with Telegram's real types | It was part of the installer at first, where no test reaches it. A function there called itself for every message with a file, and the app crashed in the first test with a real account |
| A test profile can sign in to the real servers with `MESSENGER_REAL_SERVERS=1` | Telegram sends test profiles to its test servers, where the user's account does not exist |
| The test log `archive-log.jsonl` exists only in Debug builds with `MESSENGER_ARCHIVE_TEST=1` | Counts, flags and times, never texts, names or ids |

Known limits:
- A moderator who deletes **all messages of one member** in this app: Telegram deletes them on the server first and here last. If a new message arrives in between, those messages can reach the archive as deleted.
- What waits for an answer from Telegram is in memory only. If the app quits in those seconds, the messages are not saved. The same happens without an answer: the next change in that chat is saved again as soon as the answer has come.
- Media is saved as a kind and a file name. **Changed in S5** for photos, see below.
- S4 and S5 have to check again before they show a record: the chat may be hidden or protected **since** the record was saved.

Where the key of the archive could live (S3):

| | Login Keychain | Telegram's encrypted settings (chosen) |
|---|---|---|
| Who can read it | Our app without a question, and anybody who knows the Mac password | Only who can open Telegram's own database |
| Protected by the passcode of Messenger | no | yes: with a passcode set, the settings cannot be opened without it |
| "Log Out and Erase" | needs its own step | the key goes with the settings |
| Changed signing certificate | macOS may ask for the Mac password | nothing changes |
| Weak point | the Mac password opens the archive, which L1 was built to prevent | if Telegram's settings are lost, the archive cannot be read any more |

## Archive window (S4), 2026-12-29

Chosen by the user:
- Saving starts at once: the user's own Messenger was replaced by a build of `main` with S3 on 2026-12-29, the switch is on. The old app was kept next to it and was removed at the end of S4, after the user had tried the new one.
- Languages of the window: Russian, besides English.

| Decision | Why |
|---|---|
| The archive is a page of the main window, not a window of its own | The lock and the blur already cover the main window, and "Go to Chat" and Back work as everywhere. After the lock the page is closed, or emptied when a chat lies above it |
| One row is one change, not one message: edited twice and then deleted gives three rows | That is what the user looks for: what it said before this change |
| "After" comes from the next saved text, or from the chat as it is now | The archive saves only old texts |
| Before a page is shown, its chats and messages are looked up in Telegram's database: a hidden chat, a chat or message protected from copying is left out, and a message that is stored again is not called deleted | The rule from S3. Only the rows that match the search are looked up |
| "Message deleted" and "The message was not found in the chat" are two texts | Telegram only did not find the message in the second case, see S3 |
| An edited message that is not stored on this Mac says "The current text is not on this Mac" | After signing in again the archive is there, but Telegram's own database is empty for a while |
| Search reads the records page by page and compares names, texts and file names in Swift, without case, accents and apostrophes | SQLite compares only Latin letters without case. `o'zbek`, `oʻzbek` and `ozbek` find the same. 10,000 records take 0.4 s in a Debug build |
| Records are loaded by 100 while scrolling | 10,000 rows at once are not needed |
| No numbers on the filters, unlike the prototype | They would count records that are not shown because their chat is hidden by now |
| Times without saving are found with a note every 5 minutes; a gap of more than 10 minutes is shown between the records it separates | It also covers a crash, a sleeping Mac and a switched off archive. The beginning can be up to 5 minutes too early |
| Turning saving off, a shorter time, fewer chats and "Delete Everything" ask for the finger or the passcode. Without a passcode they do not | The same check as in the lock settings |
| "Delete Everything" saves a new key first and deletes the files after it | If the app stops in between, the old file cannot be read by anyone |
| The chosen chats are kept per account in Telegram's encrypted settings | Shared data key 1002, next to the key of the archive |
| Nothing is counted, logged or shown in the title | The page is marked `sensitive`, so no copy of its state is made for the screen editor, and agents connected to Messenger cannot read it |
| A new record renews only the top of an open list, and a mark changes one row | With the whole archive of 16,000 rows on the screen, reading it again stopped the window for 2 s |
| After more than 200 new records at once an open list starts again from the top | Otherwise there would be a gap in the middle |
| The list of chats to choose from shows every chat, not only contacts, and never a hidden one | Sellers are often not in the contacts |
| A chosen group stays chosen when Telegram turns it into a supergroup | Its messages get a new chat number |
| When saving is off, old records are still removed: at every launch and when a shorter time is chosen | The user was told so |
| When a damaged file was set aside, the window says that some older records can't be read | An empty window would look as if nothing had been saved |

Known limits:
- "Important" is only a mark. It does not keep a record longer than the chosen time, and there is no filter for it.
- The search does not look at the text a message has now, only at what was saved.
- A chat whose settings this Mac has forgotten counts as not protected when a record is shown.
- A picture of the whole window, taken by a connected agent or by macOS, shows the archive like everything else on the screen. No agent is connected on this Mac.
- In English the time says "1 months" when Telegram's language files are not loaded yet. Telegram's own settings do the same.

## Deleted photos (S5, part A), 2026-12-29

Chosen by the user on 2026-12-29:
- The photos themselves are saved, and the marks are shown inside the chat. Photos come first.
- Photos take at most 1 GB. Then the oldest ones are removed, and the texts stay.
- An image sent as a file is saved up to 10 MB.
- When only a small preview is on this Mac, it is kept, and the window says that it is only a small copy.

| Decision | Why |
|---|---|
| The photo is secured with a hard link that is made on the queue of Telegram's media cache (`MediaBox.dataQueue`) | Telegram removes the file on the same queue, right after our hook. The queue is serial, so the link is always there first, and the database transaction waits for nothing: 0.2 ms for 1,000 photos. A partly downloaded file is linked the same way, so no picture waits in memory |
| The link lies in `assistant-archive/incoming` and is as encrypted as Telegram's own file. It is removed when the message is saved or refused, and the folder is emptied at every launch | The filter may wait up to 10 seconds for the settings of a chat. Nothing stays behind after a crash |
| No link is made when the message is already known to be refused (secret, view once, timer, protected, auto-delete, channel, Saved Messages) | Such a photo is never touched, not even for a second |
| For an edit the photo is read directly from the cache, and only if it was replaced | Telegram does not remove the old file then, and a photo that is still in the chat needs no copy |
| Every photo is a file of its own in `assistant-archive/photos`, encrypted with AES-GCM. The key is derived from the key of the archive, and the name of the file is part of the seal | "Delete Everything" makes a new key, so old files cannot be read by anyone. A file put under another name does not open. Inside the database the photos would be read completely at every launch, because the check for damage reads the whole file |
| The texts are saved first and for themselves. Photos follow one by one, and an error with them is ignored | The text matters more. In the first version an error with one photo took the texts of the whole batch with it; found by the review |
| The limit of 1 GB is kept while a batch is saved, not only after it | A thousand large pictures at once would first fill the disk |
| The identity of the media is a part of the record | A photo replaced by another one with the same caption, and then deleted, would have lost the second photo |
| Records from before S5 have no identity. They are treated as the same message when the kind and the name are the same | Otherwise a message that came back would look changed |
| When a damaged or unreadable archive is set aside, its photos are set aside with it and removed after the same time | A mistake with the key must not destroy them |
| A partly downloaded photo is read up to the last complete step (progressive JPEG) | The list of chats downloads only this first part. For a chat that was never opened, it is usually all there is |

Known limits:
- A photo in a chat that was not opened on this Mac is saved only as the small preview from the list of chats, or not at all. Nothing is downloaded for the archive.
- Images sent as files are not downloaded by themselves with Telegram's default settings (Settings, Data and Storage), so usually only their preview is there.
- The tiny blurred picture that comes with every message is not kept.
- An image file without a size in its data is shown in a square and cut at the edges.
- On macOS 10.13 and 10.14 no photos are saved: the system has no CryptoKit.

## Marks inside the chat (S5, part B), 2026-12-30

Chosen by the user:
- The deleted message has a red badge at the top of the bubble (variant A of three). Telegram already draws such a badge for messages that only the user can see. Ours is solid red with white text: red text on a light red ground could not be read on the blue bubbles of the dark theme.
- The marks can be hidden for a while: an item in the menu of a chat and in the menu above the chat list, or Shift+Cmd+D. It works for all chats at once, saving goes on, and the marks come back with the same item or after a restart.
- A record can be removed from the menu of a deleted message. Telegram does not say who deleted a message, so what the user deletes on the phone stays in the chat as well.

| Decision | Why |
|---|---|
| Our rows are merged into Telegram's history view before anything else looks at it, with one call in `ChatController.swift` | Telegram builds only the changed rows with three shortcuts, and all three compare views by the identity of their messages. Our messages are the same objects every time, so the shortcuts work with them and needed no change |
| A chat without records gets Telegram's own view, the same object | Nothing can differ from stock Telegram there |
| A deleted message gets a namespace of its own (1002), which counts as one of Telegram's "only for this account" namespaces | Telegram itself then refuses reply, edit, selection, pin, reaction, reading and views. A new action that Telegram adds later is refused by default |
| Reply, edit, forward, delete, pin and report are also refused in Telegram's shared permission functions, selection in the selection itself, and storing in the core | Telegram's rules for such messages have holes: a reply with Cmd+Up, an edit with the arrow key, "Select" on an album, a click on the name of the author. Found by the review; each of them would have sent the id of a deleted message to the server or stored its text outside the archive |
| Everything that Telegram collects from the visible rows (read position, views, mentions, pinned message, translation) gets the rows without ours | The read position would stop at a deleted message, and real messages would stay unread |
| The rows are read once per chat, at most 5,000 changes, and again only when something changes in this chat | Scrolling never waits for the archive |
| A chat with records waits at most 0.15 s for them when it opens, all others do not wait | Otherwise the rows would jump in after the chat is shown |
| A photo in the chat is read from the archive when it is drawn, never copied into Telegram's cache | The key of the archive has to be enough to lose everything |
| In an album with some deleted photos the badge is on the photo itself, with the time | The other photos of the album are still there |
| Updates of the chat wait in order until the first answer of the archive | The very first one carries the place where the chat opens; it must not be skipped |
| Media that is not saved is a line of text, for example "Voice message, not saved" | There is nothing to play |
| "Edited" is underlined and opens before and after, only when a saved text or photo differs from the message as it is now | Otherwise a reaction or a formatting change would look like an edit |

Known limits:
- The search inside a chat does not find deleted messages. The archive window does.
- A deleted message has no links, formatting, reply header or forward header: the archive keeps plain text.
- Messages of a basic group from before it became a supergroup are not shown as deleted in the supergroup.
- When the text of an album belongs to a deleted photo, a right click on that text opens the menu of the deleted message. The other photos keep their own menu.


## Rules, side panel, reminders (S6), 2026-12-30

Chosen by the user (the proposals of the plan were taken as they were):
- The rules work only in private chats with people. No groups, no bots, no service accounts.
- On from the start: another card number, edited after the user's reply, price changed by an edit, check of the card before sending. Off at first: deleted promise, prepayment and hurry, check of the sum before sending. After the trial on the user's own chats (no warning from any rule) the user was advised to turn on the first two, which only mark, and to leave the check of the sum off for the first week, because it interrupts.
- No system notification for a warning, only the mark in the chat. The price: an edit in a chat that is not open is seen when the chat is opened.
- "Unanswered" means questions only: older than 3 hours when the user has to answer, older than a day when the other person has to, never older than 14 days.
- Every warning can be answered with "It helped" or "False alarm". The numbers stay on this Mac.
- Our own reminders instead of Telegram's sample add-on.

| Decision | Why |
|---|---|
| Nothing about cards is stored. The newest 2,000 messages of a chat are read from Telegram's own database when the chat is opened and when something in it changes | 10 ms for the database and 4 ms for the rules, so a table of hashes and last digits is not needed |
| Rules look at meaning, not at the text: sums, cards, numbers, days, promises, negations | A spelling mistake or "4,2 mln" instead of "4 200 000" is not a change |
| What was edited in the first 2 minutes without an answer is a correction | Otherwise every typing mistake would be a warning |
| Two cards within 10 minutes without an answer between them are one set | Sellers send Uzcard and Humo together |
| Cards that begin with 8600, 9860, 5614 or 6262 count without the check digit, all others only with it | An order number of 16 digits is not a card |
| The time of an edit is the earlier one of Telegram's date and the moment it was noticed | Telegram moves the date when a reaction or a link preview arrives, and that would turn an old edit into one "after the reply" |
| "Deleted promise" and "prepayment and hurry" need a price or a card somewhere in the chat | "I'll bring it tomorrow" between friends is not a deal |
| One message has one warning, the strongest one | Two badges for one edit say the same |
| The agreed sum is the last sum both sides named, within 14 days, and another sum named by the other person ends it. The first version of a message counts, not a later edit | The template must show what was agreed |
| The warning is the badge of S5 in orange, with up to three lines | No new element in Telegram's rows |
| The question before sending is a window of our own in which Return and Escape go back to the text | In Telegram's alerts Return means "OK", and Return is the key that sends |
| Reminders are system notifications with a time, planned in macOS | The sample add-on uses a timer inside the app: nothing comes while Messenger is closed or locked. It also shows the text of the message, keeps a copy of it in an open file and does not open the message |
| The text of a reminder notification is always "You have a reminder" | macOS keeps the text from the moment it is planned, so it cannot depend on the lock |
| Reminders, answers and silenced rules are in the file of the archive | Encrypted with the same key, and gone with "Delete Everything" and "Log Out and Erase". Planned notifications that are not in the file are removed at the next launch |
| The panel is a column of ours in the main window, not an add-on panel | It is covered by the lock and the blur, and agents do not see it |
| The panel and the rules need saving to be on | They compare with what was deleted and edited, and one switch turns everything off |
| Signals of the assistant are delivered with our own `inOrder(on:)`, not with `deliverOn` | `deliverOn` runs at once when it is already on the queue. So the end of a signal could overtake its value, and the value was lost: 78 of 20,000 in a test. Since S4 it could leave the archive page or the marks in a chat empty until the next change. Found by the trial, which stopped after 42 of 301 made-up chats |
| The deal template is in Uzbek (Latin or Cyrillic) or Russian, as the last 50 messages are written | It is a text for the other person, not for the user |

### Calendar and scheduled messages, 2026-12-30

Asked for by the user after S6 was installed: see the reminders of the open chat, see all of them in a calendar, and from the calendar choose a person and set either a reminder or a message that is sent at that time.

| Decision | Why |
|---|---|
| A message that is sent later is a scheduled message of Telegram itself | It goes out from Telegram's server, also when the Mac is off. Our code has no timer that sends |
| This changes "the assistant never sends anything" from the handoff in one point: the user can schedule a message with a click on "Schedule" | The user asked for it. Nothing is scheduled by a rule, and the text is always the user's own |
| "Change or Cancel" opens Telegram's own page with the scheduled messages of the chat | Changing, cancelling and sending at once already work there |
| The check before sending also looks at a scheduled message | A wrong card number is as bad tomorrow as today |
| A reminder can end by itself when the other person writes | "Remind me if they don't answer" is the usual case in a deal |
| A time named in the message ("ertaga soat 15:00", "12 января") is the first choice in the reminder window. Words like "tomorrow" count from the day of the message | It saves the date picker in the usual case |
| Repeating reminders are left out | Simple ones first, for the trial week |
| A message with a reminder has a blue mark with the time; the button of the panel shows the number of warnings, or of reminders when there are none | The user wants to see in the chat what was planned |

Known limits:
- Files and voice messages have no badge in the chat. Their warnings are only in the panel.
- The calendar shows the scheduled messages that this Mac knows, from the newest 200 chats, the newest 200 archived chats and every chat where something was scheduled from the calendar. One that was scheduled on the phone while Messenger was closed appears after its chat was opened here.
- A message in a chat with paid messages, or where the user may not write, cannot be scheduled from the calendar. Neither can one for more than a year ahead: Telegram refuses it.
- A message that Telegram did not accept stays in the calendar in red, "could not be scheduled".
- "soat 5" without "ertalab" is read as 17:00: hours from 1 to 7 are taken for the afternoon. It is only a suggestion, with the date and time visible.
- If the other person answers while Messenger is closed, the notification still comes once. The reminder is gone after the next launch.
- Only messages that are on this Mac are compared. If the first card was sent long before that, it is not known.
- Numbers written as words ("to'rt million") are not understood.
- The check before sending does not see: quick replies, results of inline bots, the separate editor for long formatted texts, answers typed into a notification.
- A chat whose settings this Mac does not know yet has no warnings. Telegram loads them when the chat is opened.
- The list of unanswered questions leaves out only chats that are known to be protected or to delete messages by themselves; it stores nothing.
- A reminder for another account opens the chat, not the message.
- After signing out of an account its planned notification can still come once until the next launch of Messenger. It has no names in it.

## Excluded chats (S6b), 2026-12-30

Chosen by the user: every chat is saved by itself, people who write for the first time too, and the user only picks the chats to ignore. What was saved in an ignored chat disappears at once and is deleted after 7 days. A box "Delete now, without the 7 days" deletes it at once; it is off at first.

| Decision | Why |
|---|---|
| Excluded wins when any of the numbers of a chat is excluded; chosen is enough when any of them is chosen | A group that becomes a supergroup gets a new number and has to stay excluded |
| The archive itself refuses excluded chats when saving and leaves them out when reading | It is one place for the window, the chat, the page "before and after" and the deal template. A batch that waited 10 seconds for Telegram's answer is refused too, because saving and changing the list run on the same queue |
| The 7 days are counted with the time of Telegram's servers, not with the clock of the Mac. The time is taken once per launch, after the first complete answer of the server (since S6c confirmed by a second reading five minutes later), and then goes on with the counter of the Mac that nobody can set. Without a connection the count waits, and the chat stays hidden | With a wrong clock the records could have been deleted at once, without the box. Telegram's own time is the clock of the Mac plus a difference, so it is wrong for a moment when the clock is changed while Messenger runs. Both found by the review |
| Deleting goes by account and chat, never by time, in one transaction. The photo files and the journal come after it and are repeated at the next launch if the app was closed in between | Nothing of another chat can be hit, and nothing stays half deleted |
| `PRAGMA secure_delete` and an emptied journal after every deletion | SQLite only marks deleted rows as free. "Remove the Record" and the retention time profit as well |
| The second number of a group is written into the list as soon as this Mac knows it, and its 7 days begin again | Otherwise the records under the old number would stay visible, and the user was never asked about them |
| The question is a window of our own in which Return and Escape go back | In Telegram's alerts Return means "OK" |
| Hidden chats are not counted next to "Except", nor any more next to "Chosen" | The number would show that there is one |
| Chats that this Mac does not know stay excluded and are not offered in the list | The picker drops them, and leaving it with "OK" would have taken them off the list |
| A change is applied to the stored settings inside their own transaction | Before that every change wrote all settings, so two quick changes could undo each other, and a chat taken off the list could come back onto it and be deleted |
| The question before sending also stops for messages scheduled from the calendar | It has a reading of its own there, which the plan had missed |
| The archive window and the panel say "This chat is not saved" in every chat that is not saved, also a channel or a protected chat | "Nothing found" sounds as if it had been checked |
| "Unanswered" leaves out excluded chats, but not chats that are only not chosen | "Only chosen chats" works as before |
| Reminders and the calendar stay in an excluded chat | They were set by hand |

Known limits:
- A photo of an excluded chat may be linked for some seconds until the rule is applied. It is removed and never shown.
- An older build does not know the list: it saves every chat again, shows records that are not deleted yet, and drops the list when it changes a setting.
- Records of a group from before it became a supergroup are hidden and deleted only once this Mac knows both numbers.
- An archive that was set aside because it was damaged is not touched by "Delete now". It is removed after the retention time.
- Copies of the encrypted file in a backup are not reached.
- Rows that were removed by a build before S6b may still lie in free pages of the file, encrypted with the key of the archive.
- While Messenger is never online, an excluded chat stays hidden and its records are not deleted.
- "Delete now" can become "in 7 days" if Messenger is closed in the same moment and the archive does not open at the next launch. It only keeps records longer.
- If the archive cannot be read at that moment, no question is asked before excluding a chat. The 7 days apply all the same.
- The retention time ("Keep For") used the clock of the Mac from S3 on: a clock that is a year ahead would have deleted everything. **Fixed in S6c**, see below.

## "Keep For" with the right time (S6c), 2026-12-30

Approved by the user on 2026-12-30. Until then every opening, every saved message, the note every five minutes and every change of the settings deleted by age with the clock of the Mac, the first time before Telegram had answered at all.

| Decision | Why |
|---|---|
| Deleting by age is a function of its own, `ArchiveStore.removeOld(serverTime:)`, and nothing else deletes by age. It has no default time | The clock of the Mac cannot get in by mistake again |
| The time is the one of S6b: from Telegram's servers, once per launch, then the counter of the Mac that nobody can set. Without a connection nothing is deleted by age; the clean-up runs when the time is confirmed, then once a day | A wrong clock deletes nothing |
| The time counts only after two readings, at least five minutes apart and both while connected, agree to the minute (`ServerClock`). If they differ, the second becomes the first of a new pair. The seven days of S6b wait for it as well | Found by the review: Telegram's own time is the clock of the Mac plus a difference. If macOS corrects its clock in the seconds in which Telegram connects, a single reading can be wrong by a whole year, and everything would have been deleted. Asking the server for its time directly would have needed a change in Telegram's core |
| The term of a record begins with the first clean-up that finds it, not with the date in the record. The new column `counted_from` holds that moment, in the time of the servers | The date in the record comes from the clock of the Mac and may be wrong in both directions. This moment is never earlier than the saving, so nothing goes too early. It is up to a day later while Messenger is connected |
| The time of the servers is not written into the record when it is saved | At launch deletions are saved before the time is known, so those records would still have needed a rule of their own |
| The dates that are shown stay as they are, also wrong ones | They are data of the record, and nobody can say afterwards how wrong the clock was |
| What begins again when it changes: a record that is saved once more, a pause that ends, a reminder that is postponed or done | As before, when the newer date counted |
| Pauses, warnings, reminders and archives that were set aside follow the same rule. A reminder that is not done lives for the time that was planned for it plus the whole term. The note that a message was deleted goes with its last version | A clock that is behind would have removed a new reminder before it was due |
| A message scheduled from the calendar is checked under the same condition as a message that is sent at once: `ArchiveRecorder.isChecked`, used by both | Before that it was also checked in chats that are not chosen, hidden, protected or delete messages by themselves. If this Mac does not know the settings of the chat yet, it asks Telegram for them first, once, at most 10 seconds, as before saving |

Known limits:
- Records saved before S6c begin their term with the first connected launch of this build. The oldest are from 2026-12-29.
- Nothing is deleted by age in the first five minutes after a launch, or without a connection. Then a shorter term deletes nothing at that moment either, although the question says "now"; it happens once the time is confirmed.
- If Messenger is always closed within five minutes, nothing is ever deleted by age.
- An older build opens the file, but deletes with the clock of the Mac again. A deletion that it notices for an old record does not begin the term of that record again.
- Found in S6c, not changed: above 1 GB the oldest photos are removed by the date in the record. With a clock that is behind, new photos would go first.

## Chats out of the list (P1, part A), 2026-12-30

The plan was approved by the user on 2026-12-30. How it is built:

| Decision | Why |
|---|---|
| Our space is a class that conforms to Telegram's `HiddenChatsSpaceSlot`, with the number 1000. The slots of the phrases are 0 to 31 | The whole machinery of Hidden Chats works for it without a copy: about 30 packages already leave hidden chats out. Shown with tests against the real code before anything was built on it (`ProtectedSpaceTests`) |
| The list is in Telegram's encrypted settings, shared data key 1003, one list per account. Telegram's own list of hidden chats (key 1101) is changed in the same transaction | An interrupted write can't leave a chat hidden without a door |
| At launch, chats of our list that are no longer in Telegram's list are forgotten | An older build can bring a chat back without knowing our list. If a phrase hid it afterwards, it would show up in both spaces |
| Taking a chat out is refused in the space itself, not in each menu | "Show in Main List" is in three places of Telegram. All of them end in the same function, which asks our space to write the shorter list. Without the check the space refuses and asks for it |
| "Join" in a channel or group that was found by its name does nothing for a protected chat | In Telegram this button brings a hidden chat back into the list, without any question. That would have been a way around the check |
| While there are protected chats, turning off the passcode, the face check or Touch ID asks for the full check first | Found by the review: Telegram's page for turning the passcode off asks only for the passcode, and our page for the face only for one key. Whoever knew one of them could have removed the rest and then opened the door |
| When the chats close, a separate window of another chat goes back to that chat | Found by the review: a protected chat that was opened inside such a window stayed there with its history. Now true for the phrase spaces as well |
| A chat belongs to one space only, also when it is linked to a chat of the other one | Found by the review: a chat that had left a phrase space earlier came back there when it was protected, and a secret chat could show up in the other space |
| Leaving the settings page closes the chats that were shown there | Otherwise the door would have stayed open for as long as Messenger is used, without a sign of it |
| The check is `PasscodeLock` itself behind the document `passcode.check.loom` | The same waiting time, counter of wrong passcodes, history and rules as the lock. The document has no "Log Out and Erase" |
| The finger is asked for at once, unlike at the lock (K13) | The user has just clicked on the door |
| The settings page shows only the number of chats. The names appear after the check and go away when the chats close | A list of names would give away what the feature hides |
| Input counts as a click, a key or scrolling. Moving the mouse does not | The mouse crosses the window also when somebody works in another app |
| Telegram's own five minutes without input don't close our space | With a choice of 15 minutes they would close it too early |

Known limits:
- Who can open Messenger's lock can open these chats. The protection is for the time in between.
- The phone and every other device show these chats as before. The texts stay in Telegram's database on this Mac, which is encrypted as a whole; a protected chat has no key of its own.
- An older build of ours, or stock Telegram, hides these chats and has no door. Switch the feature off before going back.
- A person who types the exact username finds the chat as one that was never opened, without its history. Telegram made it so for every hidden chat.
- "Show in Main List" on the secret chat of a protected person, or on the supergroup that an old group became, does nothing: the space holds the first chat. "Back to the List" in the menu of the open chat works for them.
- The pages of Telegram that ask for the current passcode (change it, turn it off) don't count wrong tries. At an unlocked Messenger somebody can guess there without a waiting time. A guessed passcode alone doesn't open the door while both Touch ID and the face check are on; without Touch ID it does (K17). Older than this stage, not changed.
- Opening our space makes Telegram write the files of the phrase spaces again with the same content, as it does for every space, and leaves the number 1000 in its list of used slots. Neither changes anything for the phrases.
- In a second account that is open in its own window there is no door and no "Protect This Chat…". The account has to be the one of the main window.
- If the saved finger can't be read (a fingerprint was added or removed) and the camera can't check the face either, nobody passes the full check, also not at the lock. Then "Cancel" on the check for turning off the face check or Touch ID leads to the passcode page, as before this stage, so the way out stays. The door itself stays closed until the lock can be passed again.
- When a space closes, a separate window that shows more than its own chat goes back to that chat, and an open question or preview in it closes too.
- While a call with a protected person is running, closing the chats does not end the call or hide its window.
- Somebody who knows the passcode and sits at an open Messenger can delete the file `passcode-touch-id` in the profile folder, cover the camera, cancel the check for turning off the face check (the answer is then `stuck`) and turn it off with the passcode alone. Found by reading the code, not tried. Left as it is on purpose: it is the way out when the camera is broken and the fingerprint has changed.

## Locked chats that stay in the list (P1, part B), 2026-12-31

| Decision | Why |
|---|---|
| Locked chats have a list of their own: the field `l` in the settings of part A (shared data key 1003). They are never in Telegram's list of hidden chats and never behind `allowsActivity` | That list means "this chat does not exist": the row would go, calls would be declined and the chat would open without its history |
| `LockedChats` in `packages/HiddenChats` reads the stored settings and the passcode itself. Until they and the linked chats are known, every chat counts as locked | No order of start-up can leave a chat open by accident. The list waits for the same answer |
| The item of the chat list is replaced by one without content before a row is made. It holds one made-up message of fixed length with the time of the real one | The text reaches neither the row, nor VoiceOver, nor a picture of the row. There is one place instead of one per field. `withUpdatedCommunitySummary` keeps the draft and the topics |
| The dust is the spoiler effect of Loom over that made-up text. In the row of the archive it is drawn with the signs that Telegram uses for spoilers there | One line in the record of the row, and one word in the markup: a click on the dust opens the chat, instead of uncovering the made-up text |
| One closure in `MajorNavigationController.push` holds a chat back before its view is loaded. The page gets the chat as it was asked for, with its message or topic, and pushes it after the check | About 85 places open a chat and all of them end there. A cover inside `ChatController` would come after the history was loaded and read |
| Four more places ask before they go on: the preview, the separate window, the column of topics and the launch | They load a chat without that `push` |
| On closing, everything from the first locked chat upward leaves the stack and the page takes its place. In a separate window the page becomes the root | Whatever was opened from a locked chat may show it. Back and swipe have nothing to go back to |
| Gallery and picture in picture close only when they show a locked chat or when their chat is not known. Instant View and Quick Look close whenever a locked chat was opened in this session | They don't know which chat they came from |
| Leaving the settings page or our space ends the check only if no locked chat was opened since | One check opens both levels, and a locked chat must not close because a settings page does |

Known limits:
- **Until parts C and D are there, the messages of a locked chat can still be read elsewhere.** The list is in STATE.md. Part B is not installed before part C.
- An older build of ours doesn't know the field `l`. It shows locked chats like all others, and the first change it makes to its own settings removes the list. Nothing else is lost. Switch the feature off before going back, or lock the chats again afterwards.
- Mute, pin, archive, delete, "Clear History" and "Mark as Read" in the menu of a locked row work without a check, as in Telegram. They show nothing.
- The direct messages of a channel are a chat of their own and have to be locked on their own.
- A chat that is locked while the protected chats are open stays open until they close.
- A long video or a long voice recording in a locked chat counts as "no input": the chat closes when the time is over, as in part A.
- The name of a locked chat stands on the page, in the title of its separate window and in the list. Whoever must not see it needs the level "out of the list".

## No way around, for people (P1, part C), 2026-12-31

| Decision | Why |
|---|---|
| The door tells `LockedChats` whether the protected chats are open. `closed` gives the chats whose messages may not be seen now, and changes at once when the chats open or close | One answer for every place. Results on the screen go away by themselves, nobody has to look for them on closing |
| A list waits for the first answer of `closed`. A single question (`isClosed`) says yes until the locked chats are known | No order of start-up can show a message by accident |
| Quotes are covered in the history of the other chat, before a row is made. The message and the quoted part are replaced, and the version of the message changes | The text reaches neither the row nor VoiceOver, and the row is drawn again when the chats close |
| One gate in front of the three functions that open stories. The viewer itself watches whose story it shows | Six places open stories, all of them through these functions |
| The photo and video viewer asks by itself, in the one function that opens it for a message, and filters what it can page to | Search, downloads and hashtags open it from different places. Found by the review: from a photo of an open chat among the downloads, the arrow keys led to the photos of a closed one |
| When the check ends and there are locked chats, viewer, small video window and player close if they show one or don't say what they show. Instant View and Quick Look always close. Before, only after a locked chat had been opened | With the search open, a photo or a voice message of a locked chat can be opened without opening the chat |
| A photo, "before and after" and the question before sending close with the chats; the archive window stays and loads again. The page of a new reminder stays too, without the time that was named in the message | They show one message or a sum from it. The window shows other chats too, and a half-written note must not be lost |

Known limits:
- Left for part D: agents and Telegram's AI assistant, Siri and Shortcuts, pictures of the screen for an agent, plugins, the export of chats, the media list in the storage settings, News.
- Found in part C and not covered: the text on a gift in the user's own profile, the small picture of paid media in the list of Stars purchases (the large one asks), the titles of the topics of a locked forum in the quick switcher and when forwarding, the comment of a wallet transfer, a quote from a locked chat in the list of polls of a profile and in the log of the admins of a group (likely, not tried).
- The list of recent calls shows calls with a locked person: name, time and length, as the plan has it.
- A quote of the user's own message from a private chat carries no sign of the chat it comes from. If Telegram doesn't say where a quote is from, it stays readable. A quote of a message of a locked person is covered also when it comes from another chat.
- Forwarded copies and Saved Messages stay readable on purpose, also a story that somebody shared in another chat: its picture is seen there, opening it asks.
- If the check ends while the story next to the shown one belongs to a locked person, the viewer closes too.
- Within five seconds after the time is over the chats may still be open: the clock looks every five seconds, as in part A. A click on a chat asks at once.
- Input in the search or the viewer doesn't count as use (K38): results of locked chats go away when the time is over, also while somebody scrolls through them.

## No way around, for programs (P1, part D), 2026-12-31

| Decision | Why |
|---|---|
| `HiddenChatsContext.context(for:)` looks at the module that asks (`#fileID`). The module `LocalAgent` gets an answer in which protected chats are hidden like the chats of a phrase space | Telegram's agent code lies in a submodule that can't be changed, and 351 tools ask this one function. The compiler writes the name of the module, no program can choose it |
| Agents start only when the list of locked chats is known. So do Shortcuts and the accounts in the background | The old answer is a set of chats and can't say "I don't know yet". At launch the agent code looks for new messages at once |
| Plugins get the same set through Telegram's own filter for Hidden Chats, which looks at every record of every read and event | One place instead of 216 reads |
| "Replies" is hidden from programs as long as anything is protected | Its messages come from other chats, and the tools don't look at their source |
| While the protected chats are open the whole window is a protected screen: no snapshot, no picture, no text, no title. The archive window now also stops the picture, which it did not since S4 | A search result, a quote or a photo is on the screen as well as the chat. Telegram's tool for the picture never asked for protected screens |
| A web page, a mini app or Instant View that is opened while the protected chats are open is never shown to an agent, also not after they close | Nobody knows from which chat a page was opened |
| News is off for agents as long as a channel is protected | The tools read the feed without asking about chats; Telegram offers only this one switch |
| Two lists of Telegram's core (gifts of a profile, stories found by a hashtag) leave out protected people when an agent asks. Three more places in `scripts/assistant-core.patch` | These tools ask the core directly and look at no other filter |
| Calls with a protected person are neither recorded nor written down for the assistant | The recording begins by itself for every call once it is switched on |
| What the assistant is dropped on, shared or told is asked for the account it happens in. Only the few events that carry no account look at every account | A chat that is locked in one account is an ordinary chat in another |
| The old group of a locked supergroup is locked as well, for people too. For programs the channel behind locked direct messages is hidden | Both hold the same messages under another number |
| `FeatureHiddenChatsHooks.closed` now means both levels | Community, stories and the lists of this part are then covered for chats out of the list as well |

Known limits:
- Copies stay readable for programs too: forwarded messages, Saved Messages, a file or a text the user puts into the assistant by hand.
- What the assistant got before a chat was locked stays in its history, and events that already wait for Dictator (at most 48 hours) are still delivered.
- A program with permission of macOS to read other apps or to record the screen sees an open chat. Dictator has such a tool of its own (`inspect_mac_apps`); Messenger can't stop it.
- The recorder of the assistant hears everything Messenger plays, so a voice message of a protected chat that is played during a recorded call with somebody else is written down.
- An agent still sees names, times, length and outcome of calls in the list of recent calls, names in the lists of K50, and the title of a paid subscription to a protected bot.
- After a cancelled check in the share sheet, typing in the search field above the topics of a locked forum asks again.
- A story of a person out of the list that is opened by a link closes at once, without a word.
- The list of protected pages forgets a browser tab that Messenger throws out of memory and loads again later.
- If only one kind of chat is exported, the check comes also when the locked chat is of another kind.
- The page of a gift or a transfer that was opened with the check stays when the chats close.
- The inspector of the Debug build (off by default) gives no picture and no tree while the protected chats are open, except in a test profile.

## Quiet chats (U1), 2027-01-01

The plan (`u1-u2-plan.md` in the shared notes) was approved by the user on 2027-01-01 with all three recommendations: small groups are allowed with a warning, the archive goes into a tab, a silent chat shows a grey dot and "New messages".

| Decision | Why |
|---|---|
| Two levels for a chat: "Reads Itself" for groups, channels and bots, "Shows Nothing" for every chat | In a private chat the other person would see "read" for a message nobody has read, and Telegram's terms (1.4) forbid tampering with that status |
| Reading goes up to the message before the first unseen mention or answer and stops there. A topic with one is left alone | The phone takes its notification away as soon as the read mark passes the message, so a mention would be lost there |
| Telegram's "Mark as Read" is never used, also not for the one click | It marks all mentions as seen and reads only the first 20 topics of a forum |
| If the counter of mentions is missing, not confirmed, or counts one whose place is not known, nothing is read. The core is asked to confirm it, with the function that the iOS app uses for chats on the screen | After a long absence the core keeps the old count and knows that it may be wrong. On the Mac nobody asked for a confirmation until now |
| Noticed by the unread number, not by the message | One subscription for new messages, for the backlog after a start and for what came while the Mac slept |
| A pass every 10 seconds at most, with 10 steps, and never the same message twice | A busy group costs one request per pass. If the server calls a chat unread again, it is not read in an endless loop |
| The chat on the screen and chats marked as unread by hand are left alone | The line "unread messages" must not vanish while somebody reads, and a mark by hand is a wish |
| A group is read only up to the newest message that is stored on this Mac, a channel up to the newest one of the server | A mention among messages that were never loaded would be passed unseen. After the server has confirmed the counter, the rest follows |
| The one click goes through the same passes of 10, two seconds apart, and reads nothing that came after the click. It ends when the switch goes off | One way of reading, one rule. Otherwise hundreds of requests could go out at once with large forums |
| The menu item and its answer say nothing about chats that are out of the list and closed, or about secret chats | The number alone would show that there is something |
| A silent chat is covered only while something is unread in it. With a mention it keeps the sign "@" | After reading there is nothing left to hide |
| For notifications a quiet chat of both levels counts as muted on this Mac | A banner that goes away after seconds is worse than none. Mentions come through, as with Telegram's mute |
| The question before the first "Reads Itself", and the page, say that a request without a mention can be missed | The user named exactly these requests as the main problem (S7) |

For the watch of S7: quiet chats stay visible for it. Nothing in U1 hides a message, only the row, the numbers and the banner. The watch needs a mark of its own, because a message can be read seconds after it came, and it can't live from `notificationMessages` alone: messages of muted chats never arrive there.

Known limits:
- It works only while Messenger runs on this Mac. After a long absence the groups follow when the server has confirmed their counters of mentions.
- The phone can notify before the chat is read. Only Telegram's mute stops that.
- In groups of up to about 100 people the others see who has read a message, and when.
- A chat that reads itself opens at the newest message and has no line "unread messages".
- A silent chat still moves to the top of the list and shows the time. Its story and the numbers inside an open forum are as in Telegram. The number of a community in the list counts its silent chats too.
- If a mention is counted but nobody knows where it is, the chat waits until the user opens it.
- A group or channel the user has left stays on the page until it is removed there. Dropping it by itself could lose the choice when the state of a chat is wrong for a moment.
- Between looking at a topic and reading it there are milliseconds in which a new mention could be read with it. For chats without topics there is no such gap.
- An older build of ours ignores the lists and keeps them.

## The archive in a tab, with its own lock (U2), 2027-01-01

"The archive" is Telegram's folder of archived chats here, not our archive of deleted messages. In the code and the texts it is called `ArchivedChats`.

| Decision | Why |
|---|---|
| The tab is put in beside Telegram's list of tabs (`MainTab`), like the tabs of plugins, always right after "Chats" | A new kind of tab in Telegram's list changes the stored order, a document and four tests of Telegram. The price: if the user moves the tab, it is back after "Chats" with the next start |
| The archive has a navigation column of its own, and `effectiveNavigation` answers with it while the tab is shown | A forum opens as a second column. It would have opened in the tab "Chats", out of sight |
| The row stays in the narrowest window | There are no tabs, and without the row nobody could reach the archive |
| The number is grey and counts chats, not messages, without silent ones | As in the row it replaces |
| The switch for the tab is on the page "Quiet Chats", the one for the lock on "Protected Chats" | Each where its feature is. U3 may move the first one |
| "Protect the Archive" is a second source of the locked chats of P1. Nothing else was built for rows, search, notifications, quotes, export, agents and plugins | All of them ask `LockedChats` |
| A chat that leaves the archive stays locked and is written into the list of locked chats. Until it is written, the lock remembers it | Otherwise anybody at the open Messenger could read an archived chat by swiping it to "Unarchive". And the server moves a chat that is not muted back to the list with every new message |
| It is written there only when it is in the chat list again. Until then the lock is kept in memory | After a long absence Telegram removes all archived chats and puts them back page by page. Every one of them would have got a lock of its own |
| Chats that are hidden with a phrase, or out of the list, are left out of the lock, the list and the number | They have a door of their own, and a name or a number on a normal page would give them away |
| The names in the archive are behind the check too: the tab shows a page with "Open", the row names nobody | The user wants the archive locked, not only its messages |
| Whatever is open on the archive page (search, a forum) is closed before the page is covered | The search lies above the page and would have stayed on top of the lock |
| Linked chats of archived chats come from the database, never from the server | P1 asks the server for every locked channel. With hundreds of archived channels that would be hundreds of requests at every start |
| When chats get locked because they enter the archive, only viewers that show one of them close | Telegram can archive strangers by itself. Every new stranger would have closed the photo on the screen |

Known limits:
- The name of an archived chat can still be found with the search, as with every locked chat (K34 to K41).
- The discussion group of an archived channel is locked only if this Mac knows that they belong together, so usually after the channel was opened once. It is read again whenever the protected chats open or close.
- Return does not open the locked page in the tab, unlike the page of a locked chat (K36): the key belongs to the message field next to it.
- If "News" is switched on later, it stands between "Chats" and the archive until the next start.
- With more than 1,000 archived chats a change below the first 1,000 is noticed with the next change above.
- The lock of a chat that left the archive has to be taken off by hand. Whoever wants chats to stay turns on "Always Keep Archived" in Telegram's archive settings.
- An older build of ours doesn't know the switch: archived chats are open there, and its first change of the settings removes it.
