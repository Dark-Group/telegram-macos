# State

Updated: 2027-01-01

**Now:** U1 (quiet chats) is open as [pull request 19](https://github.com/Dark-Group/telegram-macos/pull/19). U2 (the archive in a tab, with its own lock) is built on the branch `u2-archive-tab`, which starts from U1, see "U2: what is tested". Neither is installed; that waits for its own yes.

P1, part D (no way around for programs, and the rare places that were left) is merged with [pull request 18](https://github.com/Dark-Group/telegram-macos/pull/18). With it the stage P1 is complete except for what "P1, part D" names as not tested and "Where a locked chat can still be read" names as left.

P1, part C (no way around the lock for a person at the open Messenger) is merged with [pull request 17](https://github.com/Dark-Group/telegram-macos/pull/17), part B (locked chats that stay in the list) with [pull request 16](https://github.com/Dark-Group/telegram-macos/pull/16), part A (chats out of the list) with [pull request 15](https://github.com/Dark-Group/telegram-macos/pull/15). All four parts were installed together in the user's own Messenger on 2026-12-31, after a checked copy of the app, its data and the face models (`2026-12-31-before-p1`). The time of the servers was confirmed there five minutes after the launch (in zsh ask for it with `/usr/bin/log show`, `log` alone is a command of the shell), and no error of the app was written. It starts and runs there; "everything works", said the user about five minutes later, without naming what was tried. The rows "not tested" of the four parts below stay open until they are seen in normal use.

S6c ("Keep For" counted with the time of Telegram's servers) is merged with [pull request 13](https://github.com/Dark-Group/telegram-macos/pull/13), its installation is described in [pull request 14](https://github.com/Dark-Group/telegram-macos/pull/14), also merged. Installed in the user's own Messenger on 2026-12-30, after a checked copy of the app and its data. The time of the servers was confirmed there five minutes after the launch, and the first clean-up ran without an error.

L4 (look first, blur only when needed) is merged with [pull request 12](https://github.com/Dark-Group/telegram-macos/pull/12). Installed in the user's own Messenger on 2026-12-30, after a checked copy of the app, its data and the face models. It opens and works there, said the user about a minute after the installation. The longer rows of the table are still to be seen in normal use.

S6b (every chat is saved, except the ones the user excludes) is merged with [pull request 11](https://github.com/Dark-Group/telegram-macos/pull/11). Installed in the user's own Messenger on 2026-12-30, after a copy of the app and the archive.

L3b (the lock opens with the finger or the passcode and one look, without turning the head) is merged and installed. The user decided on 2026-12-30 to check it in normal use instead of in series first, so the targets of the stage (at most 1 of 30 refused, half of the unlocks under 1.5 s, no phone gets through) are **not proven yet**, see below.

S6 (warnings without AI, side panel, reminders, deal template, calendar with scheduled messages) is merged into `main`, like S1, L1 to L3, S2, S3, S4 and S5. Saving is on in the user's Messenger since 2026-12-29, 21:20.

L3 (lock with the face check, blur, presence): the lock, the blur and the phone attacks are tested with the user. On 2026-12-29 the user decided to check the rest (rows "not tested" below) in normal use.

L1 (Touch ID without the Mac password) is closed: on 2026-12-29 Messenger opened with a finger alone after a restart of the Mac. S1 is merged; only its test with a second account is left, postponed by the user.

**Next:** one week of normal use, in which L4 is tried as well. V1 waits for the other app. Two rows of S3 still wait for a second account. Whatever normal use shows about L3 is fixed first.

## U2: what is tested

Telegram's archive can leave the chat list and get a tab of its own (Settings > Privacy and Security > Quiet Chats, "Archive in a Tab"), and all archived chats can be locked at once (Protected Chats, "Protect the Archive"). Both off at first and independent of each other.

| Test | Result |
|---|---|
| `swift test --package-path packages/ProtectedChats`, with the rule for chats that leave the archive | 27 of 27 |
| `LockedArchiveTests` in `scripts/assistant-core-tests`, with Telegram's real database: every archived chat, a new one, one that leaves (locked at every moment in between), one that comes back, one that only disappears, without a passcode, both switches, linked chats without a request to the server, programs, chats out of the list and of a phrase space, the page, the row, the number of the tab | 14 of 14 |
| The whole suite of `scripts/assistant-core-tests` | 137 of 137 on the new sync path; 136 and 1 skipped on the old one |
| Screen tests of the pages, with those of P1 and Telegram's own of the tab bar (temporary package) | 27 of 27 |
| Debug build; `tools/tgcheck --changed --flavour all`; `lint-deps`; `l10n lint` | passed |
| Independent review of the code | 12 findings, all fixed except one on purpose (Return in the tab). No way to a text of a closed chat was found. The worst: the invisible archive list took over the arrow keys of the tab "Chats"; an open search stayed on top of the locked page; names of chats hidden with a phrase could have appeared on the settings page. The fixes were tested, but not reviewed again |

By hand in the app, test profile with an offline account and made-up chats, 2027-01-01, one column and a wide window:

| Row | Result |
|---|---|
| The tab: number, page without a back button, no row in the list; off again | passed |
| Turning the protection on without a passcode | passed: asks for a passcode first, then the question |
| The locked tab: Cancel, wrong passcode, right passcode, "Lock" | passed |
| A chat opened from the archive, then "Lock", Escape, back | passed: the page takes its place, then the locked archive |
| Restart | passed: the tab is there, the archive is closed |
| A group leaves the archive while the chats are closed | passed: it is in the list with dust and a lock; its menu takes the lock off after the check |
| "Lock" while something is typed in the search of the archive | passed: nothing stays on top, "Open" works |
| A forum inside the tab: its column, back, Escape, "Lock" | passed |
| The lock without the tab: the row names nobody, a click asks, closing leaves the page | passed |
| Turning the passcode off while only the archive is protected | passed: question and full check |
| Turning the protection of the archive off | passed: asks for the check, then the row is Telegram's own |

Not tested:

| Row | Why |
|---|---|
| A chat that the server moves back to the list, several hundred archived chats, real hidden stories in the archive | need a network and an account. The first is tested with the database |
| Touch ID, the face, the blur, sleep with the archive open | need the user. They end in the same function as "Lock" |
| The narrowest window, menus and swipes with a real mouse, changing the theme while the archive is closed, a second account, the Russian texts on the screen | the inspector can't do it, or nobody looked |

How to run it: as for U1, with these keys in addition. Shift+Cmd+D moves the made-up group into the archive or out of it, F the forum, L makes the window wide or small again.

## U1: what is tested

A chat can be quiet in two ways. "Reads Itself" (groups, channels, bots): new messages are marked as read within seconds, up to the first mention or answer. "Shows Nothing" (every chat, only on this Mac): no number, author, text or notification. "Mark Quiet Chats as Read" above the list does it for all of them with one click. Settings > Privacy and Security > Quiet Chats, off at first.

| Test | Result |
|---|---|
| `swift test --package-path packages/ProtectedChats`: the lists, one level per chat, switched off, stored and read again, a group that became a supergroup, up to which message may be read, the distance between passes | 24 of 24 |
| `QuietChatsTests` in `scripts/assistant-core-tests`, with Telegram's real types and database: the whole chat, a mention in the middle, one that was passed, one whose place is not known, a counter that is missing or not confirmed, a message that is not stored here, 25 topics with one mention, secret chats, chats marked by hand, channels that were left; the chat on the screen, 25 chats in passes, a server that calls a chat unread again; the one click, also for 25 chats that wait for their counters, after switching off, with later messages, with a chat out of the list; rows, archive, community, locked and silent at once. A read message is still found in the database | 27 of 27 |
| The whole suite of `scripts/assistant-core-tests` | 123 of 123 on the new sync path, 122 and one skipped on the old one |
| Screen tests of the page, with those of P1 and Lockdown Mode (temporary package) | 12 of 12 |
| Debug build; `tools/tgcheck --changed --flavour all`; `lint-deps`; `l10n lint` | passed |
| Independent review of the code | 12 findings, 10 fixed. The worst two: after a long absence a mention that never reached this Mac could have been passed, and the one click left chats unread when more than ten waited for the server. Two are known limits: a gap of milliseconds for topics, and chats the user has left stay on the page. The fixes have tests, but were not reviewed again |

By hand in the app, test profile with an offline account and made-up chats, 2027-01-01, narrow window:

| Row | Result |
|---|---|
| A group that reads itself: three waiting messages, then a new one | passed: 0 unread within 12 seconds |
| A mention in it, then another message | passed: both stay unread, with "@" |
| A silent person: row, number of the tab "Chats" | passed: "New messages" and a grey dot, the number of the tab goes down by one |
| A silent chat with a mention | passed: "@" instead of the dot |
| A silent group in the archive | passed: "New messages" in the row of the archive, no number |
| The one click with one mention left | passed: the silent chat is read, "Chats left unread because of a mention or a reply to you: 1" |
| The page: picking, removing, the questions before the first chat and for a small group | passed. The questions were too long and are shorter now |
| Switching off and on, restart | passed: everything as in Telegram while off, the lists stay |

Not tested:

| Row | Why |
|---|---|
| What the phone and other people see, and how long the server takes | needs a network and an account |
| The confirmation of a counter by the real server after a long absence | the same. The part before and after it is tested |
| Real notifications | the test profile has no permission. The condition is one line next to Telegram's own for muted chats |
| The menus "Quiet Chat" and "Mark Quiet Chats as Read" with a real mouse | the inspector can't open menus. The same actions were run with test keys |
| The Russian texts on the screen, a second account, a real community | no network in the test account |

How to run it: as for P1, part D, with these keys in addition. Shift+Cmd+6 lets the chat on the screen read itself, 7 makes it silent, 8 makes it regular, 9 is the one click. S puts a message into the made-up chats (after M), T one that mentions the user, W writes level, unread number and mentions of each to the log.

## P1, part D: what is tested

Programs never get anything of a message of a protected chat, also not while the user has it open: agents and Telegram's AI assistant, Siri and Shortcuts, plugins, pictures of the screen. The export asks for the check first. The storage page, News and the small places found in part C are covered while the chats are closed.

| Test | Result |
|---|---|
| `scripts/assistant-core-tests`, five new tests with Telegram's real types: a module with the name of the agents' module asks the same question as Telegram's tools (closed, open, closed again, without a passcode, switched off); a phrase space stays as it was; nothing is answered before the list is known; the old group of a supergroup and the channel behind locked direct messages; the two lists of the core | 96 of 96 on the new sync path, 95 and one skipped on the old one |
| `LockedChatReadsTests` in `packages/LoomTelegramAPI`: all 216 reads and all kinds of events of the plugins, asked about a locked and an open chat, with and without arguments | 2 of 2: the text of the locked chat never comes through, the other one does |
| `swift test --package-path packages/ProtectedChats` | 14 of 14 |
| Telegram's own tests of `HiddenChats`, `CommunityUI`, `ChatExportUI`, `QuickSwitcher` and `WebAppUI` | 8 of 8, 2 of 2, 15 of 15, 1 of 1, 52 of 52 |
| Debug build; `tools/tgcheck --changed --flavour all` (the app and every touched package, all kinds of builds); `lint-deps`; `l10n lint` | passed |
| Independent review of the code, two passes | First: 10 findings, 8 fixed, 2 of them partly and named in the known limits. The worst: the sign for loading in the quick switcher never went away, for every forum, also with the feature off; the old group of a chat out of the list was open to agents; a call of a protected group could be written down; the text on a gift and the comment of a transfer from a person out of the list. Second, over the fixes: 5 findings, all fixed: the comment of a transfer came back when the wallet loaded, a second way to the text on a gift (the photo of a profile), topics that stayed after closing, the old group of a linked discussion group, a gap of milliseconds while a chat changes its level. These last fixes were built, typechecked and tested in the core, but not reviewed again |

Three surveys of the code by independent readers came before the work: every one of the 351 tools of the agents, every event and every way from the app to the assistant. What they found and what was done is in the decisions K49 to K54 and in the known limits.

By hand in the app, test profile `p1e` with an offline account and made-up chats, 2026-12-31:

| Row | Result |
|---|---|
| Agents, a private chat: 351 tools, the reading ones asked with and without the chat, those that change something only about the locked chat | without the lock the texts are found by `read_messages`, `get_messages` and `message_context`; closed: 0 of 389 answers; open on the screen: 0 of 389 |
| Agents, a forum with two topics | without the lock `list_topics` gives them away; closed: 0 of 389; open: 0 of 389 |
| Plugins, all 216 reads | without the lock 12 reads (private chat) and 4 (forum) hold a text; closed and open: 0 |
| Picture of the window for an agent | works while the chats are closed, refused while they are open; "current screen" then says only "protected" |
| Export of the account | passed: the check comes first, Cancel leaves no file, after the check the export asks the server and waits (offline). Found and fixed: after Cancel the button "Export" was dead until the window was opened anew |
| Quick switcher, a forum that is not locked | passed: the topics come at once, no sign for loading stays |
| Quick switcher, a locked forum | passed: check first, Cancel shows nothing, topics after the check, gone on closing |
| Restart with a locked chat, the question before the first lock with the new text | passed |

Left out of the tools on purpose: those that press on the screen (`ui_*`), our own screens (`loom_*`), add-ons, `app_settings`, `save_shortcut`, `shortcut_screen`, `reveal_download`. After the fix of the export `ChatExportUI` was tested again, 15 of 15.

Not tested:

| Row | Why |
|---|---|
| Dictator, a real plugin, Telegram's AI assistant, Siri | none is connected on purpose. The tools and reads are asked directly |
| The list of media on the storage page, the export of one chat from its menu, the topics when forwarding | the offline account has no saved media; the other two by reading the code only, they use the same functions as the rows above |
| Real News, gifts, Stars, wallet, polls of a profile, the log of the admins | need a network and an account |
| Telegram's own tests of `DataUsageUI`, `NewsUI`, `ShareUI`, `ChannelAdminUI`, `StarsUI`, `PeerMediaUI`, `WalletUI` | they can't be started outside the app project: a package they need (`RingBuffer` in the core) has no manifest in this checkout. Not changed by us |
| Touch ID, the face, the blur, sleep; the Russian texts on the screen; a second account | as in part B |

### Where a locked chat can still be read

- On purpose: forwarded copies, Saved Messages, a text or a file that the user puts into the assistant by hand; names, times and length in the list of recent calls.
- What the assistant or a plugin got before the chat was locked, and events that already wait for Dictator.
- Another program with permission of macOS to record the screen or to read other apps, while the chat is open. Dictator has such a tool of its own.
- A voice message that is played while the assistant records a call with somebody else.
- For an agent: the title of a paid subscription to a locked bot.
- The direct messages of a channel are a chat of their own and have to be locked on their own (part B). A web page or a mini app that was opened from a locked chat stays open for the person; an agent never sees it.

How to run it: as for part C, with one more key. Shift+Cmd+X asks the tools of the agents and every read of the plugins about the chat on the screen, or about "Alice Cooper", and writes to the log how many answers held a text that is only in that chat, the names of those tools, and what the picture of the window answered. It takes about 70 seconds, because tools without a network wait. Without the lock the same key shows that the texts are found. M now gives the forum two topics. Start with `open --stderr <file>` to read the log, and with `-g` to keep the window in the background: only the passcode needs it in front.

## P1, part C: what is tested

While the protected chats are closed, a person at the open Messenger sees nothing of a message of a locked chat: not in the search, not in another chat, not in our own windows. The chat, its name and its photo stay visible.

| Test | Result |
|---|---|
| `LockedChatsTests` in `scripts/assistant-core-tests`, with Telegram's real types: closed and open again, no passcode, the time before the list is known; quotes with a known message, with a quoted part, with only a name, with both; lists with messages of several chats; answers in "Replies"; everything of part B | 15 of 15. The whole suite: 91 of 91 on the new sync path, 90 and one skipped on the old one |
| `swift test --package-path packages/ProtectedChats` | 14 of 14 |
| Screen tests: archive, panel, calendar, settings, check, page, chat list, search, stories found by a hashtag, lock (from a temporary package). No Loom document changed | 141 of 141 |
| Rows of the search inside the Debug app with real data types: four locked chats, a topic, an open chat | open: 11 rows with 7 texts; closed: 6 rows, the names of all chats and the one text of the open chat |
| Rows of the chat list, as in part B | 56 finds in open rows, 0 in covered ones |
| Telegram's own tests of `HiddenChats` and `CommunityUI` | 8 of 8 and 2 of 2 |
| Debug build; typecheck of the app and of the touched packages without the Debug code (the app, `ChatListUI`, `HiddenChats`, `HiddenChatHooks`, `CommunityUI` and `AssistantUI` for beta, stable and App Store, `StoriesUI`, `GalleryUI` and `PeerMediaUI` for the App Store); `lint-deps`; `l10n lint` | passed. `ChatUI` and `PeerInfoUI` only in the Debug build: no changed line there depends on the kind of build |
| Independent review of the code, two passes | First: 6 findings, all fixed: the arrow keys of the photo viewer led from an open chat to a closed one (downloads, hashtags); audio from a link preview went on playing; the question before sending stayed open; a new message could show its quote while the history still loaded; Instant View closed although nothing was locked; a test that proved nothing. Second, over the fixes and the stories: 5 findings, 4 fixed: stories found by a hashtag led to those of a locked person; the small picture of a story that a locked person shared; a click without an effect after a cancelled check; a half-written note that was lost. One is left on purpose (the viewer also closes when the neighbouring story belongs to a locked person). These last fixes were built and typechecked, but neither reviewed nor tried by hand again |

By hand in the app, test profile `p1c` with an offline account and made-up chats, 2026-12-31, narrow window with one column:

| Row | Result |
|---|---|
| Three kinds of quotes from a locked chat in another chat | passed: name and dust while closed, the text after the check, dust again on closing, without opening the chat anew |
| Stories: a locked person in the bar above the list | passed: the check comes first. An open person: no check |
| Archive window, searched for the name of the locked chat | passed: nothing while closed, the records after the check, away on closing |
| "Unanswered" in the panel, a reminder with a note of my own, the calendar | passed: name, time and "Message in a locked chat" while closed; text and note after the check |
| Restart with locked chats | passed: rows covered after the lock |
| The question before the first lock with the new text | passed; it was too long at first and is shorter now |
| A photo of the locked chat in the viewer, closing the chats, also after going to another chat | passed: the viewer goes away with the chats |
| Music of the locked chat, played while another chat is on the screen, closing the chats | passed: sound and the bar above the chat stop |
| An answer to a message that was deleted since | found and fixed: it showed an empty quote. Now no quote, as in Telegram |

Not tested:

| Row | Why |
|---|---|
| Real results of the search, hashtags, music picker, communities, a personal channel, "Replies" | need a network. The filters are tested with Telegram's types, the search also inside the app |
| A story that is really shown, swiping from person to person, stories found by a hashtag, closing them with the chats | the offline account has only empty stories |
| The panel for a reply or a forward above the input, the arrow keys of the viewer over downloads and hashtags | by reading the code only; the cover itself is tested |
| Picture in picture, Quick Look, Instant View, "Now Playing" on the lock screen of the Mac | by reading the code only |
| The separate window in Lockdown Mode | by reading the code only |
| Touch ID, the face, the blur, sleep; the Russian texts on the screen; a second account | as in part B |

Where a locked chat can still be read: see "P1, part D".

How to run it: as for part B, with these keys in addition. Shift+Cmd+Q puts three quotes from "Alice Cooper" into the chat with "Alice" (after M), V opens the archive, C the calendar; R also checks the rows of the search. `TG_OFFLINE_SEED_STORIES=1` adds twenty people with stories, `MESSENGER_ARCHIVE_SEED` and `MESSENGER_DEAL_SEED` as in S4 and S6. J makes a gap below the new message, so older messages of that chat stay on "loading".

## P1, part B: what is tested

A chat can be locked: it stays in the list, its messages are covered, and it opens with the check of the lock. "Protect This Chat" in the menu of a row or of an open chat, three choices.

| Test | Result |
|---|---|
| `swift test --package-path packages/ProtectedChats`: one level at a time, what an older build reads and writes, what keeps an open session, everything of part A | 14 of 14 |
| `LockedChatsTests` in `scripts/assistant-core-tests`, with Telegram's real types: the list, both levels, no passcode, switched off, restart, two accounts, secret chat, supergroup, discussion group, the time before the list is read; nothing of a message is in a covered item (private chat, group, forum, channel, secret chat, archive, community, promoted chat); other rows stay the same objects | 11 of 11. The whole suite: 87 of 87 on the new sync path, 86 and one skipped on the old one |
| The record that the row is drawn from, inside the Debug app with real data types: 18 rows, looked at for text, sender, draft, picture name, topic, the name of a chat in a community, ticks | 56 finds in open rows, 0 in covered ones |
| Notifications, inside the Debug app: message, answer in "Replies", story, topic, another chat | only the first four are covered: no name, text, photo, answer field or topic |
| Screen tests: page, settings, check, chat list; a page that is held back loads no view (from a temporary package) | 69 of 69 |
| `loom test chatlist.list` | 11 of 11 |
| Debug build; typecheck for beta, stable and App Store; `ProtectedChats` for macOS 10.13; `lint-deps` | passed |
| Independent review of the code | 7 findings, 6 fixed: the column of topics stayed in a separate window; the same chat in two accounts; a column that was still loading; a chat that loaded for a moment on its way out of the list; a preview that closed while it was used; an unrelated check that was cancelled. One is left open on purpose (stories, below). A second look at the fixes found one more gap in the first of them, also fixed; that last change was not reviewed again |

By hand in the app, test profile `p1b` with an offline account and made-up chats, 2026-12-31:

| Row | Result |
|---|---|
| First question before the first lock, none before the second | passed |
| Locking the chat that is on the screen | passed: the page takes its place at once |
| The row: lock, dust, number of new messages; also while the chat is open; light and dark | passed |
| A click on the row, also on the dust | passed: asks at once. Found and fixed: a click on the dust only uncovered the made-up text |
| Link to a message, arrow keys, profile | passed: the page waits, Return asks |
| Return on a highlighted row, preview, separate window | passed: asks at once |
| Cancel, wrong passcode, right passcode | passed |
| New messages while locked | passed: only the number changes, it stays after the page was shown |
| Closing with the menu, with Cmd+L and after one minute without input | passed, also with the chat in a separate window, a profile over another chat and an open preview |
| Back and Escape after closing | passed: the chat below, or nothing |
| Another chat and back while it is open | passed: no second check |
| Settings page over an open locked chat, then back | passed: the chat stays open. Without an open chat, leaving the page ends the check |
| Locked to out of the list, and back to locked | passed: the first without, the second with the check |
| Taking the lock off with Cancel and with the check | passed |
| Turning the passcode off, then on again | passed: question with the number, full check, the row is readable without a passcode and covered again with the next one |
| Switching off | passed: question with both numbers, check, the row and the click are Telegram's own |
| A forum: row, page, column of topics after the check, closing | passed: the column goes away too. Found and fixed: a click on the row did not ask at once |
| A group in the archive: the row of the archive, the row inside it | passed: name and signs instead of the text, then dust |
Not tested:

| Row | Why |
|---|---|
| Touch ID, the face, the blur, sleep and the screen lock with locked chats | need the user. They end in the same function as Cmd+L and the menu |
| Gallery, picture in picture, Quick Look, Instant View and the player when the chats close | the offline account has no media. By reading the code only |
| Real notifications, and those that were delivered before a chat was locked | the test profile has no permission for notifications. The function that covers them is tested, the removal only by reading |
| Launch with a locked chat, a second account in a window of its own, a real secret chat, a real supergroup | need a network or a second account. The links between chats are tested with Telegram's types |
| The narrow window with one column; menus with a real mouse; the Russian texts on the screen | the inspector can't do it, or nobody looked |

Where a locked chat can still be read: see "P1, part C".

How to run it: as for part A, with these keys in addition. Shift+Cmd+O locks the chat on the screen, E takes the protection off, U takes it out of the list; H is the last item of our menu above the list ("Lock"); B shows the preview and G the profile of "Alice Cooper"; M adds a group in the archive, a forum, a channel and one more person; R looks for texts in the records of covered rows, N prints covered notifications, A turns the automatic lock off (otherwise the app locks after five minutes without the real mouse). The keys of the window need the window in front: start the app with `open -n`, not from a shell.

## P1, part A: what is tested

Chosen chats leave the list and open with the check of the lock. Settings > Privacy and Security > Protected Chats, off at first.

| Test | Result |
|---|---|
| `swift test --package-path packages/ProtectedChats`: closing rule with a fake clock, list per account, stored settings | 11 of 11 |
| `ProtectedSpaceTests` in `scripts/assistant-core-tests`, against the real code of Hidden Chats: our space opens, a phrase space next to it stays as it was, taking a chat out needs the check, "Join" can't bring it back, calls, secret chat, supergroup, restart, switching off with two accounts | 10 of 10. The whole suite: 76 of 76 on the new sync path, 75 of 75 on the old one (one does not apply there) |
| `swift test --package-path packages/PasscodeUI`: also the common counter of wrong passcodes | 101 of 101 |
| Screen tests of the check, the settings and the card, together with those of the lock, the archive and Telegram's Hidden Chats | 102 of 102 (from a temporary package) |
| Debug build; typecheck for beta, stable and App Store; `ProtectedChats` for macOS 10.13 | passed |
| Independent review of the code, twice | 9 findings, then 6 about the fixes. Fixed: 12. Known limits in DECISIONS.md: 3 (two by design, one older than this stage). The worst: the page of Telegram that turns the passcode off was a way around the face, and a protected chat stayed open in the separate window of another chat. The last fixes were not reviewed again |

By hand in the app, test profile `p1a` with an offline account and made-up chats, 2026-12-30:

| Row | Result |
|---|---|
| Turning it on without a passcode | passed: the app asks for a passcode first |
| Question before the first chat; none before the second | passed |
| A protected chat: list, search, quick switcher | passed: it is not there |
| New messages in it | passed: only the number at the door changes ("Protected Chats · 3") |
| The check: wrong passcode, Cancel, right passcode | passed |
| Lock (Cmd+L) over the open check | passed: the check is gone and does not come back |
| Closing with the menu, with Cmd+L, after one minute without input, by leaving the settings page | passed, also with the chat on the screen |
| Restart while the chats are open | passed: closed, the chat is not on the screen |
| A protected chat inside the separate window of another chat | passed: on closing, the window goes back to its own chat |
| A shorter time without a check, a longer one with it | passed: the check appears, Cancel changes nothing |
| "Back to the List" with Cancel and with the check | passed |
| Names in the settings only after the check | passed |
| Turning the passcode off | passed: the question, then the full check |
| Switching off | passed: question with the number, check, the chat is back, the menus are Telegram's own |
| A phrase space of Telegram next to it: create, open, leave | passed; our door is not offered there |

Not tested:

| Row | Why |
|---|---|
| **Touch ID, the face, a covered camera, the closed lid at this check** | need the user. The rules are those of the lock (`UnlockRule`), tested as units |
| **The blur closes the chats** | needs the face check, so a real face. By reading the code only |
| Sleep, screen lock, change of the account | by reading the code only |
| Folders, archive, notifications, Dock badge, share lists | Telegram's own filter for hidden chats. Our chats are in the same list, but nobody looked at each place |
| A real call from a protected chat, and whether the phone goes on ringing | only a test of the code that the Mac neither shows nor declines it |
| Unpinning, two real accounts, a real secret chat, a real group that becomes a supergroup | need the network. The last three by tests of the code |
| The way out when neither the saved finger nor the camera works; a chat that is still loading while the chats close | both come from the second review, by reading the code only |
| Menus with a real mouse | the inspector can't open them. The same items were run with test keys |
| Texts in Russian on the screen | not looked at |

How to run it: a Debug build with `TG_ISOLATED_PROFILE=<name>`, `TG_OFFLINE_SEED=<any folder>` and `MESSENGER_PROTECTED_TEST=1`. Then Shift+Cmd+U takes the open chat out of the list or puts it back, Shift+Cmd+Y runs our item above the list, Shift+Cmd+J puts a new message into the chat with "Alice Cooper" and fills the gaps of the offline list, Shift+Cmd+K opens the chat in its own window, Shift+Cmd+P opens "Alice Cooper" inside every such window, Shift+Cmd+1 and 2 choose 1 and 15 minutes, Shift+Cmd+I only writes the state to the log.

## S6c: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: the clock a year ahead and behind, also while saving; no connection, then a connection; one second before and after the term; a late deletion, warnings, pauses, reminders, archives that were set aside; an archive without the new column; the clock corrected while Telegram connects; the 7 days of S6b as before | 123 of 123 |
| `scripts/assistant-core-tests`, both sync paths | 66 of 66 on the new one, 65 of 65 on the old one (one does not apply there) |
| An archive written by the code of `main` before S6c, opened by this one with the clock of the Mac 400 days ahead, then by the old one again, then by this one | every row is the same each time, and both save into it |
| 100,000 records, encrypted, Debug | the first clean-up 2.0 s, the daily one 0.13 s, deleting all of them 4.2 s, on our own queue |
| Independent review of the code | 6 points. Serious: the time of the servers could be wrong by a year if macOS corrected its clock while Telegram connected. That one and three small ones are fixed; the 1 GB of photos and the way back to an older build are known limits in DECISIONS.md. The fixes were not reviewed again |

In the app, test profile with an offline account and made-up records, clock of the Mac 400 days ahead of the made-up time of the servers, 2026-12-30:

| Launch | Records, photos |
|---|---|
| 320 records and 56 photos are made | 320, 56 |
| Without the time of the servers; 10 new records from changes in a chat | 330, 58: nothing deleted |
| With the time of the servers, one minute later | 330, 58: nothing deleted |
| With the time of the servers, 366 days later | 10, 2: the 320 are gone. The 10 were deleted in the chat once more in the launch before, so their term began again |

In the user's own Messenger, 2026-12-30: the system log says "The time of the servers is confirmed, the clock of the Mac differs by 0 s" 5 min 13 s after the launch. No error, and the journal of the archive was empty in the same minute, as after every clean-up.

Not tested:

| Row | Why |
|---|---|
| A clock of the Mac that is really wrong | the clock of the user's Mac is never changed; made-up times only |
| A message scheduled from the calendar in a chat that is not saved, or whose settings this Mac does not know | by reading the code only |

`MESSENGER_SERVER_TIME` counts as confirmed at once. With it, `MESSENGER_ARCHIVE_SEED` dates its records before that time and not before the clock of the Mac.

## L4: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/FaceCheck`: every row of the table of L4 with a fake clock, the tests of L3 in the strict mode, a live stranger who then holds up a photo | 108 of 108 |
| The new photo test with the check of L3 | fails, so the weakness was real |
| `swift test --package-path packages/PasscodeUI`: old settings, order of the choices, corners | 100 of 100 |
| Screen tests of the lock, the settings and the history | 50 of 50 (from a temporary package) |
| Strict mode against the code of L3, random events | no difference in 1.6 million steps; the same for "Don't Blur" and for Messenger in focus |
| Full check and check of the lock against L3b, random sequences | no difference in 60,000 |
| The stricter quick check on the kept recordings | 0 phones opened, as before; the user refused in 2 more of 777 checks |
| Independent review of the code | 8 findings, all fixed. The worst: a click could end a look that had begun, and a look that was cut off by another window was not repeated. The fixes were not reviewed again, but went through the same random comparison |
| The real cover and windows in a small test program, another app in front, camera refused | passed: blurred when the interval ends, locked after the set time |
| The same with the window hidden behind another one | passed: no look at all, covered after the interval, one quick check when it is seen again, then it waits for the click |
| Corners of the cover against a real window of macOS 27.3 | the same shape, also after resizing |
| Settings and history on the screen, English, light and dark | drawn outside the app and looked at |
| Debug build | succeeded |
| The user's own Messenger, 2026-12-30 | installed, unlocked and running. "Everything works", said the user about a minute later, too early for the rows that take a minute or more |

Not confirmed yet:

| Row | Why |
|---|---|
| Everything with a real face: working next to Messenger, second monitor, leaving, coming back, another person, a phone with a picture | on the user's list for normal use |
| Another app at the camera (FaceTime, Zoom) | on the user's list for normal use. Before that the flag was read only while no camera was in use |
| Lid closed, dark room, call in Messenger | by unit tests only |
| Mission Control, full screen, minimized and shown again (the chat may be seen for a moment while the window opens), media viewer, separate chat | minimizing is on the user's list, the others are not |
| Texts in Russian on the screen | on the user's list for normal use |
| Changing the setting with Touch ID or the passcode in the app | by unit and screen tests only |
| Battery and memory with one look a minute; false blurs in one working day (target: at most 3) | normal use |

A test build must not be started on the user's Mac while they work: on 2026-12-30 it came to the front although it was started in the background, and was closed at once. How often the camera was wrong: Settings > Privacy > Passcode Lock > History of Checks > "Probably by mistake".

## S6b: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: every row of the behaviour table, two accounts, groups with two numbers, a late batch, one second before and after 7 days, a wrong clock of the Mac, an interrupted deletion, reminders | 108 of 108 |
| `scripts/assistant-core-tests` with Telegram's real types: excluded chats, an upgraded group, hidden chats in the list, settings written by S6 and read by S6, changes at the same time | 66 of 66 on the new sync path, 65 of 65 on the old one (one does not apply there) |
| Screen tests with the question, the row "Except" and the texts for a chat that is not saved, `AssistantArchiveFlowTests` | 29 of 29 (from a temporary package) |
| An archive written by the build before S6b, opened by this one, and then by the old one again | both open it; the records of other chats are untouched |
| Text of a deleted chat in the decrypted pages of the file and its journal, also in an archive written before S6b | none |
| 100,000 records in one chat, 1,000 excluded chats, encrypted, Debug on a busy Mac | hidden after 0.01 to 0.16 s; deleted in 0.4 to 1.1 s, on our own queue; 1,000 messages saved in 0.2 to 0.5 s |
| Independent review of the code, twice | first time 10 points, second time 3 about the fixes; the serious ones are fixed, the rest are known limits in DECISIONS.md. The worst: with a wrong clock of the Mac the 7 days could have passed at once. The last fix, three lines, was not reviewed again |

By hand in the app, test profile with an offline account and made-up records, 2026-12-30:

| Row | Result |
|---|---|
| List of chats: every chat, without Saved Messages | passed |
| Question for one, five and eight chats: numbers, most important first, five names at most | passed |
| Return, Escape and "Back" at the question, "Back" at the passcode | passed: nothing changed |
| A wrong passcode, then the right one | passed |
| Lock (Cmd+L) over the open question | passed: it is closed, nothing changed |
| An excluded chat: archive window, marks, panel, "Unanswered", its own archive page | passed: gone at once, and the texts say that it is not saved |
| "Save This Chat Again" in the menu | passed: the records are back, no question |
| "Delete now" | passed: the photo files are gone, the journal is empty, and saving the chat again brings nothing back |
| Restart, then two edits and eight deletions in an excluded chat | passed: nothing was saved, no copy of a photo was left |
| "Only chosen chats": no row "Except", no item in the menu; an excluded chat that is picked there is back and is not deleted after the 7 days | passed |
| Light and dark | passed |
| Seven days, with a made-up server time: half a minute before and one minute after | passed: before it everything is there, after it exactly the photos and records of this chat are gone; another chat is untouched |
| The user's own Messenger, a chat of the user's choice, 2026-12-30: excluded, then saved again within the 7 days | passed, checked by the user: the chat disappeared and its records came back |
| The same questions with Touch ID instead of the passcode | not watched separately: a test profile cannot press the finger, and the user did not say which of the two was used |
| Texts in Russian on the screen | the question was drawn with them outside the app and looked at; the other texts were **not seen** on the screen yet |
| A real group that becomes a supergroup, two real accounts, a chat hidden after it was excluded | by tests of the code only |
| The time of Telegram's servers with a clock of the Mac that is really wrong | **not tested**, only by reading the code and with made-up times |

How to run it with made-up records: as for S4; `MESSENGER_ARCHIVE_SEED` now also creates seven more people with a chat each. `MESSENGER_SERVER_TIME=<Unix seconds>` sets the time from which the 7 days are counted.

## L3b: what is tested

The lock without the movement of the head, pull request 10, merged. Installed in the user's own Messenger on 2026-12-30.

| Test | Result |
|---|---|
| Unit tests: `packages/FaceCheck`, `packages/PasscodeUI` | 66 of 66, 98 of 98 |
| Screen tests of the lock, the settings and the history | 50 of 50 (from a temporary package) |
| Phone in front of the camera, simulated on the kept recordings (one phone, several versions of the models) | 0 of 1,809 opened |
| The user, simulated on recordings that the liveness layer was fitted with | 1,018 of 1,026 opened |
| The user, simulated with a liveness layer that never saw the recording | 733 of 791 opened, 54 taken for a fake |
| Saved full checks of the user by day, decided again with the new rule | 88 of 90 opened, 2 ended before the answer; with the movement it was 83 |
| Independent review of the code, twice | 7 findings: 6 fixed, 1 accepted, see DECISIONS.md. The second time 1 small one, fixed. Random attacks by the reviewer: 0 of 360,000 with one kind of picture opened; 4 of 120,000 with a print and a phone that change every few frames. The full, quick and presence checks decide as before in 180,000 random sequences |
| Finger and one look in the user's own Messenger | opened, once, under 1.5 s |
| 30 unlocks by day, 30 in the evening | **not done**: the user checks it in normal use, the history counts by itself |
| At the lock, 20 each: photo on a phone, video on a phone, video with head turns | **not done** |
| Phone in the user's hand, second person behind | **not done** |
| Dark room: white light while the finger is asked for | **not tested** |
| The switch "Also ask to turn the head" at the real camera | **not tested** |

Before L3b, from the history of the user's own Messenger: 19 of 34 checks at the lock opened, 77 of 85 at the blur.

How to count a series: Settings > Privacy > Passcode Lock > History of Checks > How Often > Count From Now. The screen then shows only new checks: every result, the likeness and the wait after the finger.

## S6: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: sums, cards, words, rules, check before sending, unanswered questions, reminders, time from a text, months, an archive written by S5 | 87 of 87 |
| Made-up chats in Uzbek (Latin, Cyrillic) and Russian | 19 of 19 found, 0 false alarms in 27 ordinary chats |
| Number formats: sums / numbers that are not sums / cards | 49 / 56 / 22 texts, all right |
| Long and hostile texts, a chat of 2,000 messages with 10 cards each | every text under 0.2 s, the chat under 1 s (Debug) |
| `scripts/assistant-core-tests` with the reading of a chat, exclusions, live changes, stored settings, 300 openings of one chat, 20,000 answers in a row | 62 of 62 on the new sync path, 61 of 61 on the old one (one does not apply there) |
| Reading 2,000 stored messages when a chat is opened, Debug | 10 ms in Telegram's database, 4 ms for the rules when the texts are known, about 70 ms the first time |
| Screen tests with the panel, the reminder, the question before sending and the rules in the settings, `AssistantArchiveFlowTests` | 24 of 24 (from a temporary package) |
| Independent review of the code, three times | 13, 8 and 8 findings, all fixed; the fixes of the last round were not reviewed again. The worst: a message with a huge number ("100000000 mlrd") closed the app, and a chat was read on after it was closed |

Trial of all seven rules on every private chat stored on the user's Mac, 2026-12-30, counts only: **no warning and no question from any rule**, so no false alarm. The sample is small, because Messenger is used since 2026-12-28 and keeps only what was opened or loaded here; the week of normal use is the real test. The slowest chat took 11 ms to read and 14 ms to check.

By hand in the app, test profile with an offline account and a made-up deal, 2026-12-30:

| Row | Result |
|---|---|
| Warnings in the chat: another card, price after the reply, deleted promise, prepayment and hurry | passed; with bubbles and without, dark and light |
| A click on a warning: the earlier message, or the text before and after | passed |
| "It helped", "False alarm", the menu of a message, the number on the button | passed |
| Question before sending: Return, Escape and "Back" keep the text, only a click sends; the same for an edit | passed |
| The same with hidden marks | passed |
| The same for the caption of a photo | **not tested** by hand |
| Panel next to the chat, together with the panel of an add-on (Quick Notes) | passed |
| Panel in a narrow window | **not tested** |
| Lock (Cmd+L) with the panel open, and back | passed: nothing is shown, the rows are empty until it is unlocked |
| Panel under the blur | **not tested**: the cover lies over every window, see L3 |
| Reminder while Messenger is closed | passed: macOS delivered it |
| A click on that reminder while Messenger is closed | passed on 2026-12-30 in the user's Messenger: after signing in the message opened |
| "Confirm the deal" takes the sum both sides named, not the edited one | passed |
| A warning in a real chat | **not seen yet**: no rule had a reason so far |
| Rules, panel or saving switched off | passed: no marks, no button, no question |
| Calendar: a month, points on the days, a reminder about a person, a scheduled message, Telegram's page to change it | passed. The user scheduled a message to Saved Messages in their own Messenger and Telegram delivered it |
| Check before sending on a message scheduled from the calendar | passed: "Back" sends nothing, "Send Anyway" makes one message |
| Lock over the calendar and the window for a new item | passed: both close, nothing is left on the screen |
| Reminders of the open chat first in the panel, the blue mark on a message | passed |
| A reminder that ends when the other person writes | passed: it was gone after a new message, the other one stayed |
| Panel, deal template, reminder and lock in the user's own Messenger, texts in Russian | passed on 2026-12-30, seen by the user |

How to run it with a made-up deal: as for S4, plus `MESSENGER_DEAL_SEED=<seconds>`, which fills the chat with "Alice Cooper" and after that time edits a price, deletes a promise and sends another card. `MESSENGER_REMINDER_SECONDS=<n>` makes every new reminder due after n seconds. `MESSENGER_RULES_TRIAL=1` tries all rules on the stored private chats 10 seconds after the launch and writes only counts to `rules-trial-0.json` in the profile folder; it shows and saves nothing else.

## S5, part B: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`, now also: one record is removed together with its photos | 57 of 57 |
| `scripts/assistant-core-tests` with the rows of the chat: place by time, albums, topics, a message that came back, chats that must show nothing, our copy is refused by Telegram's database | 45 of 45 on the new sync path, 44 of 44 on the old one (one does not apply there) |
| Screen tests with the page "before and after" | 15 of 15 (from a temporary package) |
| Merging 5,000 deleted and 200 edited messages into a view, Debug | 4.6 ms, once per change |
| Independent review of the code | 14 findings, all fixed. The worst: a click on the name of the author would have stored the deleted text in Telegram's database, and three ways could have sent the id of a deleted message to the server |
| In the app, test profile, 400 made-up messages, 8 deleted while the chat was open | passed: texts, a photo, one photo of an album, an own message, each in its place by time |
| "Edited" opens before and after, with bubbles and without | passed |
| Menu of a deleted message: only "Copy Text" and "Remove the Record"; the record and its photo file are gone afterwards | passed |
| The other photos of an album keep Telegram's menu | passed |
| Arrow key up: edits the last real message, not the deleted one | passed |
| Scrolling through all pages and back; restart of the app | passed: the marks and the scroll position stay |
| A click on the author of a deleted message; the media of the profile | passed: the deleted photo is not there |
| Hide and show the marks with Shift+Cmd+D | passed; the same item is in the menu of the chat, it was seen but not clicked |
| Both core patches on a copy: applied, removed, applied again | the same result both times, equal to the working core |
| Switch off: the chat is Telegram's own again, the album has only its real photos | passed |
| Dark and light theme, with and without bubbles; Escape in the full view of a photo | passed |
| Marks in topics, in a real group, with a real second person | **not tested** in the app, only in the core tests |
| The user's own Messenger, a text deleted on the phone | passed on 2026-12-30: the badge appeared in the chat |
| The same with a new photo; Shift+Cmd+D | passed on 2026-12-30, seen by the user |
| "Edited" in a real chat | **not tested** by the user |

How to run it with a made-up chat: as for S4, plus `MESSENGER_CHAT_SEED=<seconds>`, which fills the chat with "Alice Cooper" and deletes eight messages after that time.

## S5, part A: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: photo files, wrong key, retention, limit, lost files, a photo that cannot be stored, an archive written by S4 | 56 of 56 |
| `scripts/assistant-core-tests`: the photo is readable after Telegram removed its file, every deletion path, replaced photos, partly downloaded photos, everything that is never saved | 31 of 31 on the new sync path, 30 of 30 on the old one (one does not apply there) |
| Screen tests of the archive with photos, `AssistantArchiveFlowTests` | 14 of 14 (from a temporary package, see Known limits) |
| 1,000 deleted photos at once: our part of Telegram's transaction | 0.2 ms; making the links takes 0.3 s on the queue of the media cache |
| 1,000 photos of 200 KB at once, saving on our own queue, Debug | 0.3 s |
| Independent review of the code | 11 findings: 10 fixed, of one (a picture that does not open) the main case |
| In the app, test profile, offline account: two photos and two texts deleted | passed: both photos saved, no link left behind |
| Photo in the archive page and in full | passed in the dark theme |
| Light theme, Escape in the full view | passed (with part B) |
| The user's own Messenger, a photo deleted on the phone | passed on 2026-12-30: it opens in the archive window, no copy was left behind |
| The archive written by S4, opened by this build in the user's Messenger | passed: it opened and took the new photo |

How to run it with made-up photos: as for S4, plus `MESSENGER_ARCHIVE_DELETE=<seconds>`, which deletes the photos and two texts of the offline account after that time. The folder in `TG_OFFLINE_SEED` needs a `photo.jpg` and a `photo.png`.

## S4: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: store, search, comparison of texts, pages, settings | 39 of 39 |
| `scripts/assistant-core-tests` with Telegram's real types: a chat hidden or protected by now, a message that came back, a group and its channel, pages, chosen chats | 21 of 21 on the new sync path, 20 of 20 on the old one (one does not apply there) |
| Screen tests of the archive and its settings, `AssistantArchiveFlowTests` | 10 of 10; with the lock and privacy screens 69 of 69 (from a temporary package, see Known limits) |
| `swift test --package-path packages/PasscodeUI`: the lock, whose check is now shared with the archive | 84 of 84 |
| Independent review of the code | 10 findings, 8 fixed and 2 in part: a damaged file is reported in the window, another reading error is not; a connected agent cannot read the page, but could still take a picture of the window |
| Reading and searching 10,000 records, Debug | 0.37 s |
| 10,000 changes (16,000 rows) in the app, Debug: scrolling | events at most 10 ms late while flinging; the oldest record is reached; 52 MB at the start, 103 MB with every row loaded |
| The same: marking a record as important | shown after 0.07 s, near the top and at row 3,200 |
| Light and dark, empty, nothing found, saving off, one chat | pictures of every state looked at |

By hand, 2026-12-29:

| Row | Result |
|---|---|
| The user's own Messenger: a message deleted on the phone is found by search | passed, within seconds |
| Texts in Russian | passed, seen by the user |
| Entries in the menu of a chat and in the menu above the chat list | passed (test profile, made-up records) |
| Go to Chat for a deleted message | passed: opens at the message closest in time |
| Saving off: wrong passcode, Escape, right passcode; on again without a question | passed |
| A shorter time: question, then the passcode | passed |
| Delete Everything: new files, the new key opens them after a restart | passed |
| Lock (Cmd+L) with the archive open | passed: the page is closed. Under a chat it is emptied and filled again after unlocking |
| Choosing the chats: every chat is offered, the passcode is asked, the row says "Chosen: 1" | passed |
| The same questions with Touch ID instead of the passcode | **not tested**: a test profile cannot press the finger |
| Archive under the blur | **not tested**: the cover lies over every window, see L3 |
| A chat hidden, or protected from copying, after its messages were saved | by tests of the code only |
| Go to Chat for an edited message that is still in the chat | **not tested** by hand |
| Notice about a time without saving, after a real night of sleep | **not tested**, with made-up times only |

How to run it with made-up records: a Debug build with `TG_ISOLATED_PROFILE=<name>`, `TG_OFFLINE_SEED=<any folder>` and `MESSENGER_ARCHIVE_SEED=<number of changes>`, after turning the switch on (see S2). The records are written only when the archive of that profile is empty.

After a change of `TelegramLibraries.json` Xcode does not sign the helper service `LoomCompileService` again. Before installing a build run `codesign --verify --deep` on it; if it fails, delete every `LoomCompileService.xpc` in the build products and build once more. The same happens to `TelegramShare.appex` after a change of `ru.lproj/Localizable.strings`: delete it in the build products and inside `Messenger.app/Contents/PlugIns`, then build again.

## S3: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit`: store, filters, retention, format of the file | 21 of 21 |
| `scripts/assistant-core-tests`: the hook in the real core against Telegram's fake server, filters and kinds of media with Telegram's types | 15 of 15 on the new sync path, 14 of 14 on the old one (one does not apply there) |
| Two independent reviews of the code | 10 and 6 findings; 15 fixed, one is a known limit in DECISIONS.md |
| Both patches applied, applied again, removed, applied again on a copy of the core | the core is unchanged after removing |
| The archive in the real app, test profile `s3test` | the file is encrypted from the first byte and opens again at the next launch |
| 1,000 deletions at once, in Telegram's transaction | 25 ms instead of 20 ms, 9 runs each |
| 1,000 deletions at once, saving on our own queue | 53 to 68 ms |
| Launch with the offline account, archive off / on, 4 runs each | window after 0.37 to 0.61 s / 0.32 to 0.78 s; 45 to 46 MB / 45 MB, once 60 MB |

Manual list, 2026-12-29, the user's own account in the test profile `s3real`, another person for the private chat:

| Row | Result |
|---|---|
| Delete one | passed: text, sticker, voice message |
| Delete many at once | passed: five messages |
| Album | passed: deleted by the user, and by the other person; a changed caption saves the old one |
| Edit twice, by the other person | passed: both old texts saved |
| Edit only a reaction | passed: not saved |
| Deletion by the other person | passed |
| Deletion while the app is closed | passed: all five saved 4 seconds after the next launch |
| Deletion of our own message in this app | passed: not saved |
| Our own edit | passed: not saved |
| Chat with auto-delete | passed: not saved |
| Edits in broadcast channels | passed: not saved |
| Photo that can be viewed once | no such event arrived in the test, so by tests of the code only |
| Whole chat deleted for both sides | **not tested**: the user's chat with that person must not be deleted. Waits for another account |
| Two accounts | **not tested** by hand, by unit tests only. Waits for another account |
| Secret chat, chat with copy protection, hidden chat | by tests of the code only |
| Launch with the signed-in account, archive on, 4 runs | window after 0.34 to 0.50 s, 58 to 61 MB |
| Launch with the signed-in account, archive off | 8 launches: 3 times a window after 0.36 to 0.39 s, once after 0.85 s, 57 to 62 MB. In the other launches the window did not reach the screen within 15 s although the app was running, probably because another desktop was in front |
| Sending | **not measured**: nothing is inserted in the code that sends, and S1 has no figure to compare with. The five messages of the test were sent from another device |

The first test with the real account crashed the test window (a message with a file); fixed, and covered by a test since then.

How to run it: start the app with `TG_ISOLATED_PROFILE=<name>`, `MESSENGER_REAL_SERVERS=1` (to sign in with a real account) and `MESSENGER_ARCHIVE_TEST=1` after turning the switch on (see S2). Every change adds a line with counts, flags and times to `archive-log.jsonl` in the profile folder, never texts or names.

## S2: what is tested

| Test | Result |
|---|---|
| `swift test --package-path packages/AssistantKit` | 1 of 1, 12 s with an empty cache, without building the app |
| `python3 -B tools/lint-deps` | "deps ok", nothing new |
| Build of the app with the module | succeeded, 2 min 28 s |
| Test profile `s2test` with the offline account | the chat list opens and looks as before |
| Switch off, then on | passed: "AssistantKit is on" is in the system log only when the switch is on |
| Launch at the sign-in screen, no account, 4 runs | window after 0.34 to 0.40 s, 38 MB after 10 s; 82 MB in the first run of a new profile. Baseline: 1.00 to 1.62 s, 75 to 81 MB |
| Launch with the offline account, 4 runs after the first | window after 0.35 to 0.41 s, 43 to 44 MB; the very first launch after the build 3.32 s, 90 MB |
| Launch with the user's own account | not measured: the user's Messenger is not touched |
| Rehearsal of a Telegram update | done, numbers and steps in [HOOKS.md](HOOKS.md#merging-a-telegram-update) |

The launches of S2 were started in the background (`activates = false`), so they do not prove that Messenger became faster, only that it did not become slower.

The switch is in Settings > Privacy and Security > Deleted and Edited Messages since S4. To turn it on in a test profile from the Terminal:

```bash
defaults write org.darkgroup.messenger.isolated.<profile> assistant.enabled -bool YES
```

### Answers for S3

**Does the Debug signature allow a Keychain item for the database key? Yes, in the login Keychain.** Tested with a small program signed with the same certificate, bundle ID and entitlements as the app:

| Try | Result |
|---|---|
| Data protection Keychain (`kSecUseDataProtectionKeychain`) | refused, -34018: a required entitlement is not present. The Debug build has no provisioning profile |
| Login Keychain: add, read | works, no question |
| Read by a second, different build with the same signature | works, no question |
| Read by a program with another signature | refused, -25293. Questions were switched off in the test; normally macOS asks the user for the Mac password, so whoever knows it can read the item |

Telegram's own database key is stored the same way, and its items are in the login Keychain of this Mac for every profile of our Debug build: `readDatabaseDeviceKey` in `Telegram-Mac/account/AccountManagerSetup.swift` uses the data protection Keychain when the entitlement is there and the login Keychain when not. S3 can follow it, no Secure Enclave file is needed. Two limits: such an item cannot ask for a finger, and if the signing certificate changes, macOS may ask the user for the Mac password once.

**Does `sqlcipher` build as a dependency under `swift test`? Yes.** A temporary package of the same shape as `AssistantKit`, with `.package(path: "../../submodules/telegram-ios/submodules/sqlcipher")` and the product `sqlcipher`, built and passed in 10 s: SQLCipher 4.21.0 community, a file written with a raw 256-bit key, a wrong key refused (error 26), the text not readable in the file, FTS5 available. No build of the app is needed. Not tried: the same dependency inside the app, where Postbox already links `sqlcipher`.

## L3: what is tested

Debug build, test profile `l3test` with the offline account, 2026-12-29.

| Test | Result |
|---|---|
| Unit tests: `packages/FaceCheck`, `packages/PasscodeUI` | 55 of 55, 84 of 84 |
| Independent review of the code | 10 findings: 9 fixed, 1 is a limit of any lock inside the app (see PLAN.md, L3). The fixes have unit tests where that is possible; the viewer under the blur, the menu bar and the camera without a picture are not checked by hand |
| Screen tests of the lock, the settings and the face check | 48 of 48 (from a temporary package, see Known limits) |
| Finger and face at launch | passed, likeness 0.80 |
| Finger with the camera covered | passed: stayed locked after three tries and asked for the passcode as well; finger and passcode opened it, the history says "opened without the face" |
| Passcode and no face, Touch ID off | the passcode alone opened after three tries, as K17 says |
| Phone in front of the camera, lock | 0 of 3 passed |
| Phone in front of the camera, blur | 0 of 18 passed: 15 fake, 3 nobody |
| Blur when Messenger loses focus | passed: no text can be read, clicks are swallowed |
| Blur removed by the user's face | 8 of 8 recorded, about 1.2 s, likeness 0.51 to 0.90 (limit 0.5) |
| Blur becomes a lock | seen after a long wait; the exact time is checked by unit tests only |
| Making the protection weaker asks for the passcode | the question appears; the change itself was not finished by hand |
| Learning the face | passed with the first design; the new design with the round picture was not tried with the camera |
| Presence: user sits still, leaves, comes back; camera off between looks | not tested |
| Another person in front of the Mac, or next to the user | not tested |
| Lid closed | not tested |
| Photo and video viewer under the blur, menu bar | not tested by hand |
| Dark room with the white screen | not tested |
| Call, full screen, Mission Control, 30 times Cmd+Tab, choosing a file | not tested |
| No passcode and no face check | passed: nothing is covered when Messenger loses focus, the camera stays off for 14 s of switching; other differences from stock Telegram not compared |
| False blurs in one working day | not counted |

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
PATH="/opt/homebrew/bin:$HOME/.cargo/bin:$PATH" CARGO_PROFILE_RELEASE_STRIP=none xcodebuild -workspace Telegram-Mac.xcworkspace -scheme Telegram -configuration Debug -destination 'platform=macOS,arch=arm64' -skipPackagePluginValidation -skipMacroValidation MACOSX_DEPLOYMENT_TARGET=12.0 build | grep -E "error:|\*\* BUILD"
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

## Weak spots of Telegram's own Hidden Chats

Found while P1 was analysed, by reading the code. They matter to whoever uses the spaces with a phrase. Issues are switched off in the repository, so this list is the record.

1. **Fixed in P1, part A:** the blur did not close a hidden space, so the face alone (which takes the blur off) showed the chats again.
2. **Partly:** a call from a hidden chat is answered with "busy" on the server, so the phone probably stops ringing too. Not so for our protected chats; for the phrase spaces it stays as Telegram made it.
3. The window of a community shows the last message of a hidden chat: `packages/CommunityUI` has a filter for locked chats since P1, part C, but none for hidden ones.
4. A notification from the chat "Replies" can show the text of a discussion in a hidden channel (`NotificationListener.swift`).
5. "Now Playing" of macOS shows the sender of a voice message while it plays.
6. News "For You", the window for gifts (birthdays), frequent contacts in the full export and some tools for agents (news, player, text on a gift, stories found by a hashtag, recent calls, pictures of the screen, open pages, calls that are written down) do not look at hidden chats.
7. Hiding a pinned chat unpins it on the phone too.
8. "Join" in a channel or group that was found by its name brings a hidden chat back into the list without a question. Closed for our protected chats, open for the phrase spaces.
9. **Fixed in P1, part A:** a hidden chat that was opened inside the separate window of another chat stayed there after the space was closed, and a voice message went on after a change of the account.
10. The pages that ask for the current passcode (change it, turn it off) don't count wrong tries.

Found while U2 was tested, in Telegram's own tab "Chats" as well: with a chat open in a wide window, Option+Down onto a group with topics shows the topics without header and without the column of chats. A click on a tab repairs it. Seen only in the offline test account; not ours, not fixed.

4, 5 and 7 apply to our protected chats as well, and so does the window for gifts in 6 (names of people with a birthday). The rest of 3 and 6 is closed for them since P1, part D, and open for the phrase spaces.

## Known limits
- `LoomTelegramUITests` does not compile in Telegram's own code (`RevealThinkingTests.swift` uses `TextBox.revealPath`, which the pinned Loom does not have), so `swift test` in `packages/LoomTelegram` fails. The lock tests were run from a temporary package that contains only them. `tools/tests/passcode-integration/run.py` is outdated too: it looks for code that `AppDelegate.swift` no longer has.
- The next Telegram release may move the lock to other files, see the end of [HOOKS.md](HOOKS.md).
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
- A second Telegram account: for the postponed S1 test, and for two rows of S3 (whole chat deleted for both sides, two accounts).

Already received: API ID and hash in `Telegram-Mac/Secrets.xcconfig` (format checked, never print them), the app name, permission to install the tools.
