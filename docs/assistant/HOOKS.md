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
| L3b | `packages/Localization/Sources/Localization/LocalizableExtension.swift` | The line of S4 now also covers keys that begin with `Passcode`: Telegram's servers do not know ours, so the Russian texts come from the app. A key without a translation falls back to English |
| L3b | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | Russian texts for all our keys of the lock; new keys at the end, clearer hints; `Strings+PasscodeUI.swift` is generated |
| L3b | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeLoomScreens.swift`, `PasscodeSettingsLoomLibrary.swift`, `Loom/settings.passcode_settings.loom` | The switch for the movement, and a hint when the user is hardly known |
| L3b | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | `faceHistory.state` has all checks for the counts; `changeFace` knows `turn` |
| L3b | `packages/LoomTelegram/Tests/LoomTelegramTests/FaceCheckFlowTests.swift`, `PasscodeSettingsFlowTests.swift`, `PasscodeLockFlowTests.swift` | Tests of the above |
| L4 | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeSettingsLoomLibrary.swift`, `Loom/settings.passcode_settings.loom` | The switch for the blur became the choice "When Messenger Is Not in Focus" |
| L4 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | `changeFace` and the state of the settings know `away` instead of `blur` |
| L4 | `packages/LoomTelegram/Tests/LoomTelegramTests/PasscodeSettingsFlowTests.swift`, `FaceCheckFlowTests.swift` | Tests of the above and of "Probably by mistake" in the history |
| L4 | `Telegram-Mac/en.lproj/Localizable.strings`, `Telegram-Mac/ru.lproj/Localizable.strings` | Eight new keys, one removed, one changed; `Strings+PasscodeUI.swift` is generated |
| S2 | `Telegram-Mac/app/main.swift` | One line: `installAssistantHooks()` |
| S2 | `Telegram.xcodeproj/project.pbxproj` | 13 lines in eight places that add `AssistantHooksInstall.swift` and link `packages/AssistantKit` |
| S3 | `scripts/prepare-telegram-ios.sh` | Applies `scripts/assistant-core.patch` after Telegram's patch; `--reverse` removes ours first |
| S3 | `tools/lint-deps.allow.json`, `tools/lint-deps.baseline.json` | One line each: `AssistantKit` links SQLCipher itself, see DECISIONS.md |
| S3 | `Telegram.xcodeproj/project.pbxproj` | Two lines that copy `AssistantKit.framework` into the app (phase "Copy Files", next to `SharedCore`), four that add `AssistantArchiveMapping.swift` |
| S3 | `Telegram-Mac/account/SharedAccountContext.swift` | One line: a test profile signs in to Telegram's real servers with `MESSENGER_REAL_SERVERS=1`. Without it Telegram sends test profiles to its test servers, where a real account does not exist |
| S3 | `Telegram-Mac/Info.plist` | Camera text: pictures of the face check are kept in its history |
| S3 (patch) | `TelegramCore/Sources/State/Sync/StateReplay+Messages.swift` | One line each in `applyDeleteMessagesWithGlobalIds`, `applyDeleteMessages`, `applyEditMessage` |
| S3 (patch) | `TelegramCore/Sources/State/StoredMessageConfirmation.swift` | One line in `deleteStoredMessagesAsReceivedDeletion` |
| S3 (patch) | `TelegramCore/Sources/State/HistoryViewStateValidation.swift` | One line each in `syncCoreHistoryValidationStoreAnswer` (edits) and `syncCoreHistoryValidationCommit` (deletions): supergroups after a long absence |
| S4 | `Telegram-Mac/packages-integration/hooks/LoomPluginsInstall.swift` | One line at the end of `refreshHooks()`: `addAssistantMenus()` adds our item to the menu of a chat and to the menu above the chat list |
| S4 | `Telegram-Mac/packages-integration/hooks/LocalAgentHooksInstall.swift` | Two lines: while the archive is open, a connected agent (Dictator) cannot read the page. It is named as a protected screen, like the passcode |
| S4 | `packages/Localization/Sources/Localization/LocalizableExtension.swift` | One line in `_LocalizedStringFor`: keys that begin with `Assistant.` are looked up in the language files of the app, because Telegram's servers do not know them |
| S4 | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | Keys `Assistant.*` at the end, UTF-16 |
| S4 | `packages/SettingsUI/Sources/SettingsUI/Loom/settings.privacy.loom` | One row that opens our settings, after the security card; `Strings+SettingsUI.swift` is generated |
| S4 | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeControllers.swift`, `PasscodeLoomLibrary.swift` | Mode `confirm`: asks for the passcode and changes nothing |
| S4 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | Library `assistantArchive` |
| S4 | `Telegram.xcodeproj/project.pbxproj` | Nine lines in six places that link `packages/AssistantUI` |
| S4 | `tools/lint-deps.allow.json` | Three lines: why `AssistantUI` needs its dependencies |
| S4 (patch) | `TelegramCore/Sources/State/AssistantMessageHook.swift` (our file) | The observer is read and changed under a lock, because the switch now works without a restart |
| S5 (patch) | `TelegramCore/Sources/State/AssistantMessageHook.swift` (our file) and the four lines with `willDelete` | The media cache is passed to the observer |
| S5 | `packages/TelegramMediaImages/Sources/TelegramMediaImages/LoomMediaImages.swift` | `localTransformation` can turn a picture the way its file says |
| S5 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | Description of the media of a record |
| S5 | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | Two new keys, two changed ones; all begin with `Assistant.` |
| S5 | `tools/lint-deps.allow.json` | One line: why `AssistantUI` needs `TelegramMediaImages` |
| S5 (patch) | `TelegramCore/Sources/SyncCore/SyncCore_Namespaces.swift` | Our namespace of deleted messages in `allEphemeral` |
| S5 (patch) | `TelegramCore/Sources/Utils/StoredMessageFromSearchPeer.swift` | One line: our copy of a deleted message is never stored. Telegram stores a message when the name of its author is clicked |
| S5 (patch) | `Postbox/Sources/MessageHistoryView.swift` | One initialiser that copies a view with other entries |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatController.swift` | **One call** after `historyViewUpdate`: our rows are merged into the view |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatController+ScrollHandling.swift` | Seven lines: read position, views, mentions, pinned message and paging do not see our rows |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatCompactVisibilityBadge.swift`, `ChatCompactTextItem.swift`, `ChatCompactMediaItem.swift` | The red badge; a click on a saved photo; an album selects only its real photos |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatCompactChromeEdit.swift`, `ChatCompactMediaChrome.swift`, `ChatLoomDrawnRowActions.swift`, `ChatLoomDrawnRowNative.swift` | "Edited" that opens before and after |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatLoomDrawnVisual.swift` | The saved photo is drawn from the archive; the badge on a photo of an album |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatCompactListChrome.swift`, `ChatCompactCardItem.swift` | The same "Edited" without bubbles and on cards |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatMessageMenuItems.swift` | The menu of a deleted message is only ours; "Select" on an album leaves deleted photos out |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatCompactMediaActions.swift`, `ChatCompactChrome.swift`, `ChatHistoryRowActions.swift` | No reply by swipe, no share button, no shortcuts of an AI agent for a deleted message |
| S5 | `packages/ChatUI/Sources/ChatUI/ChatController+HistoryQueries.swift`, `packages/ChatHistoryModel/Sources/ChatHistoryModel/ChatHistoryKeptMessages.swift` | The saved scroll position and the reload after a gap use a normal message id |
| S5 | `packages/ChatHistoryModel/Sources/ChatHistoryModel/ChatInterfaceState.swift` | A deleted message can never be a part of a selection |
| S5 | `packages/MessageUtils/Sources/MessageUtils/MessagePermissions.swift` | One line in each of the seven functions that allow delete, forward, reply, edit, pin and report |
| S5 | `packages/TelegramMediaImages/Sources/TelegramMediaImages/PhotoFetchStatus.swift` | A saved photo counts as already downloaded |
| S6 | `packages/ChatUI/Sources/ChatUI/ChatCompactVisibilityBadge.swift`, `ChatCompactTextItem.swift`, `ChatCompactMediaItem.swift` | The badge takes its colour and icon from our file, and has up to three lines for a warning |
| S6 | `packages/ChatUI/Sources/ChatUI/ChatLoomTextBubble.swift`, `ChatLoomDrawnRowActions.swift`, `ChatLoomDrawnRowNative.swift` | "Edited" has a region of its own, so a click on a warning and a click on "Edited" are two things |
| S6 | `packages/ChatUI/Sources/ChatUI/ChatHeaderBubblesView.swift` | The button of the side panel shows the number of warnings |
| S6 | `packages/ChatUI/Sources/ChatUI/ChatController+SendingActions.swift` | One line before a text is sent or an edit is saved: the check before sending |
| S6 | `packages/PreviewSenderUI/Sources/PreviewSenderUI/PreviewSenderLoomLibrary.swift`, `PreviewSenderLoomScreens.swift`, `Telegram-Mac/packages-integration/hooks/PreviewSenderUIHooksInstall.swift` | The same check for the caption of a photo or a file |
| S6 | `Telegram-Mac/app/ApplicationContext.swift` | Four lines in `updateEntertainmentSidebar`: our side panel next to the chat |
| S6 | `Telegram-Mac/utils/UNUserNotifications.swift` | One line: a click on our reminder |
| S6 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | New functions of the library `assistantArchive` |
| S6 | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | New keys, all begin with `Assistant.` |
| S6 | `Telegram.xcodeproj/project.pbxproj` | Four lines that add `AssistantPanelInstall.swift` |
| S6b | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | Function `isSaved` and new descriptions in the library `assistantArchive` |
| S6b | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | 21 new keys, all begin with `Assistant.` |
| P1a | `packages/HiddenChats/Sources/HiddenChats/HiddenChatsSettings.swift` | One word: the key of Telegram's list is public, so our list and theirs change in one transaction |
| P1a | `packages/HiddenChats/Sources/HiddenChats/HiddenChatsEntry.swift`, `HiddenChatsContext.swift` | The context knows our list (`protectedPeerIds`, `protectedSlot`): "Join" can't bring a protected chat back, a phrase space forgets a chat that is ours by now, and a linked chat (secret chat, supergroup, discussion group) stays in the space it was chosen for. `withAssociated`: a chat with its linked chats |
| P1a | `packages/HiddenSpaceUI/Sources/HiddenSpaceUI/HiddenChatsPhraseController.swift` | One line: "Change Phrase" and "Delete Space" are not offered in our space |
| P1a | `Telegram-Mac/packages-integration/hooks/HiddenChatsHooksInstall.swift` | Seven places: leaving every space ends our check and session too; the five idle minutes leave our space alone; "Delete Space" never runs in it; `closeHiddenOverlays` is no longer private and also runs after a change of the account; separate windows go back to their own chat |
| P1a | `Telegram-Mac/account/SupportAccountContext.swift` | `leaveChats`: closes the separate windows of hidden chats, and takes the others back to the chat they were opened for |
| P1a | `Telegram-Mac/app/ApplicationContext.swift`, `packages/TGUIKit/Sources/NavigationViewController.swift` | `updateHiddenChatsMode`: our card instead of the one about the phrase, and a chat that is still loading when a space closes is not shown any more (`dropWaitingPush`) |
| P1a | `Telegram-Mac/account/SharedWakeupManager.swift` | One line: calls from closed protected chats are left out before Telegram looks at them |
| P1a | `packages/WidgetUI/Sources/WidgetUI/WidgetHiddenSpaceLoomLibrary.swift`, `WidgetLoomScreens.swift`, `EmptyChatLoomLibrary.swift`, `EmptyChatViewController.swift` | The card names its document |
| P1a | `packages/PasscodeUI/Sources/PasscodeUI/PasscodeLock.swift`, `PasscodeLoomScreens.swift`, `PasscodeSettingsLoomLibrary.swift` | Two parameters (text of the Touch ID dialog, ask at once), the screen `passcode.check`, the full check before the passcode, the face check or Touch ID is turned off while there are protected chats |
| P1a | `packages/SettingsUI/Sources/SettingsUI/Loom/settings.privacy.loom` | One row that opens our settings |
| P1a | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json`, `TelegramLibraryAccessors.swift` | Library `protectedChats` |
| P1a | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | New keys, all begin with `Assistant.Protected.` or `Passcode.Check.` |
| P1a | `Telegram.xcodeproj/project.pbxproj` | 17 lines that add two files and link `packages/ProtectedChats` |
| P1b | `packages/HiddenChats/Sources/HiddenChats/HiddenChatsContext.swift`, `packages/HiddenChats/Package.swift` | Two lines: every account has its `locked` chats; the package depends on `ProtectedChats` |
| P1b | `packages/ChatListUI/Sources/ChatListUI/ChatListController.swift` | The items of locked chats are replaced before a row is made; no "typing" and no mark of the assistant for them; a click on a row is remembered, so it asks at once |
| P1b | `packages/ChatListUI/Sources/ChatListUI/ChatListRowsLoomLibrary.swift` | In the record of a covered row: the small lock (the icon of a closed topic), dust, no button of a mini app, "locked" for VoiceOver |
| P1b | `packages/ChatListUI/Sources/ChatListUI/Loom/chatlist.list.loom` | One word, without a marker because a Loom document has none: the text of a covered row takes no clicks (`disabled(chat.covered == true)`) |
| P1b | `packages/ChatListUI/Sources/ChatListUI/ChatListRowItem.swift`, `ForumUIMethods.swift` | One line each: the preview and the column of topics ask first |
| P1b | `packages/TGUIKit/Sources/MajorNavigationController.swift` | `holds`: one closure and one condition at the top of `push` |
| P1b | `Telegram-Mac/account/SupportAccountContext.swift` | One line: a separate window asks first |
| P1b | `Telegram-Mac/app/ApplicationContext.swift` | At launch a locked chat or profile is not loaded in advance |
| P1b | `packages/NotificationsCore/Sources/NotificationsCore/NotificationListener.swift` | `deliver` became two functions, so the part that covers a notification can be tested; locked chats and the source of an answer in "Replies" are covered as well |
| P1b | `packages/GalleryUI/Sources/GalleryUI/PIPVideoWindow.swift` | `pipVideoChat`: which chat the small video window belongs to. Replaced in P1c |
| P1b | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json` | Two functions of the library `protectedChats` for the page |
| P1b | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | New keys, all begin with `Assistant.Locked.` or `Assistant.Protected.Level.`; seven texts of part A changed |
| P1c | `packages/ChatListUI/Sources/ChatListUI/SearchController.swift` | Messages and topics of closed chats leave the results of the search. The filter is no longer private, so the check in the Debug app can call it |
| P1c | `packages/ChatListUI/Sources/ChatListUI/DownloadsLoomLibrary.swift`, `PeersListController.swift` | Downloads: the same, also for the sign that there are any |
| P1c | `packages/ChatListUI/Sources/ChatListUI/CommunityListLoomLibrary.swift` | The search inside a community; no "typing" next to a covered message |
| P1c | `packages/CommunityUI/Sources/CommunityUI/CommunityViewLoomLibrary.swift`, `packages/CommunityUI/Package.swift` | The last message of a closed chat is covered, for the window and the list of a community |
| P1c | `packages/PeerMediaUI/Sources/PeerMediaUI/SendAudioLoomLibrary.swift` | Music picker: no music of closed chats |
| P1c | `packages/PeerInfoUI/Sources/PeerInfoUI/PeerInfoController.swift` | The last post of a personal channel in a profile is covered |
| P1c | `packages/HiddenChatHooks/Sources/HiddenChatHooks/FeatureHiddenChatsHooks.swift`, `packages/ChatUI/Sources/ChatUI/ChatLoomScreens.swift` | `closed`, `covered` and `holds` for packages that don't know `HiddenChats` |
| P1c | `packages/ChatUI/Sources/ChatUI/ChatController.swift` | Two lines: quotes from closed chats are covered, and messages of closed chats leave lists of other chats (hashtags, "Replies"); the same for new messages that are shown while the history still loads |
| P1c | `packages/ChatUI/Sources/ChatUI/ChatInputAccessoryLoom.swift` | The panel above the input: a reply to a closed chat and an unsent forward from one are covered, and drawn again when the chats close or open |
| P1c | `packages/GalleryUI/Sources/GalleryUI/GalleryHooks.swift`, `GalleryViewer.swift`, `PIPVideoWindow.swift`, `Telegram-Mac/packages-integration/hooks/GalleryUIHooksInstall.swift` | The viewer asks before it opens a message of a closed chat, leaves such messages out when somebody goes from picture to picture, and says which chats it shows (`shownChats`, instead of `pipVideoChat` of P1b) |
| P1c | `packages/StoriesUI/Sources/StoriesUI/StoryModalController.swift`, `StoryChatContent.swift`, `StoryFoundListLoomLibrary.swift`, `StoryViewersLoomLibrary.swift` | Stories of a closed chat ask first, are left out of the row of people and of the stories found by a hashtag, show no small picture in the list of people who shared a story of the user, and close with the chats |
| P1c | `Telegram-Mac/account/SupportAccountContext.swift` | One line: a separate window asks once more after the question of Lockdown Mode |
| P1c | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | One new key `Assistant.Locked.Message`, two texts changed |
| P1c | `tools/lint-deps.allow.json` | One line: `CommunityUI` may use `HiddenChatHooks` |
| P1d | `packages/HiddenChats/Sources/HiddenChats/HiddenChatsContext.swift` | `context(for:)` knows which module asks (`asker`), and gives the agents' module an answer in which protected chats are hidden; `linkedPeers` is no longer private |
| P1d | `Telegram-Mac/packages-integration/hooks/LocalAgentHooksInstall.swift` | News, player, picture of the screen, current screen, list of widgets, rewriting before sending, events ("message sent", "link opened"), menu of a message, everything the user can drop the assistant on, sharing with it, recording of calls, accounts in the background; an agent can't change our own screens |
| P1d | `Telegram-Mac/app/AppDelegate.swift`, `Telegram-Mac/app/AgentScripting.swift` | Agents and Shortcuts wait until the list of locked chats is known |
| P1d | `Telegram-Mac/packages-integration/hooks/LoomPluginsInstall.swift`, `LoomUIContextExtensions.swift` | Plugins and the reading library use the visibility for programs |
| P1d | `Telegram-Mac/packages-integration/hooks/DevInspectorInstall.swift` | The inspector of the Debug build answers "hidden chat" while protected chats are open, except in a test profile |
| P1d | `packages/WebAppUI/Sources/WebAppUI/MiniAppAgentBridge.swift` | Pages opened while protected chats are open are never given to an agent |
| P1d | `scripts/assistant-core.patch`: `StarGifts.swift`, `StoryListContext.swift`, `AssistantMessageHook.swift` | `ProfileGiftsContext` and `SearchStoryListContext` leave out protected people when an agent asks (`AssistantPrograms`) |
| P1d | `packages/HiddenChatHooks/Sources/HiddenChatHooks/FeatureHiddenChatsHooks.swift`, `packages/ChatUI/Sources/ChatUI/ChatLoomScreens.swift` | `isClosed`, `quotesCovered`, `historyCovered` and `afterCheck` for packages that don't know `HiddenChats`; `closed` means both levels |
| P1d | `packages/ChatExportUI/Sources/ChatExportUI/ChatExportController.swift`, `ChatExportManager.swift`, `Loom/export.account.loom` | Both exports ask for the check first; the button works again after a cancelled check (`runningExport` already keeps a second export away); people out of the list are missing among the frequent contacts |
| P1d | `packages/DataUsageUI/Sources/DataUsageUI/StorageUsageUIState.swift`, `StorageUsageLoomLibrary.swift`, `StorageUsageMediaListLoomLibrary.swift` | No media of closed chats in the lists of the storage page |
| P1d | `packages/NewsUI/Sources/NewsUI/NewsFeedService.swift` | No posts of closed channels in "Added", "For You" and the search |
| P1d | `packages/StarsUI/Sources/StarsUI/PeerMediaGiftsLoomLibrary.swift`, `StarGiftNftHelpers.swift`, `StarGift_Nft_Controller.swift`, `Star_ListScreenLoomLibrary.swift` | A gift with a text asks first; the quick look and the first text of a collectible leave it out while the chat is closed; no picture of paid media from closed chats |
| P1d | `packages/WalletUI/Sources/WalletUI/WalletHomeLoomLibrary.swift`, `WalletControllerSupport.swift`, `WalletTransactionLoomLibrary.swift` | A transfer with a comment asks first; an open transfer leaves the comment out while the chat is closed |
| P1d | `packages/QuickSwitcher/Sources/QuickSwitcher/QuickSwitcherLoomLibrary.swift`, `packages/ShareUI/Sources/ShareUI/ShareModalLoomLibrary.swift`, `Loom/share.modal.loom` | The topics of a locked forum ask first |
| P1d | `packages/PeerMediaUI/Sources/PeerMediaUI/PeerMediaPollsLoomLibrary.swift`, `packages/ChannelAdminUI/Sources/ChannelAdminUI/ChannelEventLogLoomLibrary.swift`, `packages/ChannelAdminUI/Package.swift` | Quotes from closed chats are covered in the polls of a profile and in the log of the admins |
| P1d | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | One new key `Assistant.Locked.Programs`, two texts changed |
| P1d | `tools/lint-deps.allow.json` | One line: `ChannelAdminUI` may use `HiddenChatHooks` |
| U1 | `packages/ChatListUI/Sources/ChatListUI/ChatListController.swift` | Silent chats: number, author and text leave the item before a row is made, next to the line of P1; no "typing" for them |
| U1 | `packages/ChatListUI/Sources/ChatListUI/ChatListRowsLoomLibrary.swift` | One condition: no button of a mini app in the row of a silent bot |
| U1 | `packages/CommunityUI/Sources/CommunityUI/CommunityViewLoomLibrary.swift`, `packages/ChatListUI/Sources/ChatListUI/CommunityListLoomLibrary.swift`, `packages/HiddenChatHooks/Sources/HiddenChatHooks/FeatureHiddenChatsHooks.swift`, `packages/ChatUI/Sources/ChatUI/ChatLoomScreens.swift` | `preview`: a silent chat inside a community shows neither number nor text there, and no "typing" |
| U1 | `packages/ChatListUI/Sources/ChatListUI/SearchController.swift` | Four places: no number next to a silent chat in the search |
| U1 | `packages/NotificationsCore/Sources/NotificationsCore/NotificationListener.swift` | One condition: a quiet chat counts as muted, so only mentions come through |
| U1 | `Telegram-Mac/packages-integration/hooks/HiddenChatsHooksInstall.swift` | Two lines: silent chats leave the numbers of the Dock, the tabs, the folders and other accounts the same way as hidden ones; the settings are read at the start |
| U1 | `packages/SettingsUI/Sources/SettingsUI/Loom/settings.privacy.loom` | One row, without a marker because a Loom document has none |
| U1 | `packages/LoomTelegram/Sources/LoomTelegram/Resources/TelegramLibraries.json`, `TelegramLibraryAccessors.swift` | The library `quietChats` for the page |
| U1 | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | New keys, all begin with `Assistant.Quiet.` |
| U1 | `tools/lint-deps.allow.json` | One line: `AssistantUI` may use `HiddenChats` |
| U2 | `Telegram-Mac/app/MainViewController.swift` | The archive tab: its object, its start, size, theme and title; `effectiveNavigation` answers with its column while it is shown, `listNavigations` gives both; `tabMenus` is no longer private |
| U2 | `Telegram-Mac/app/ApplicationContext.swift` | One line: the column of the tab gets the same distance from the buttons of the window |
| U2 | `packages/ChatListUI/Sources/ChatListUI/ChatListController.swift` | No archive row while there is a tab, except in the narrowest window; the archive row of a locked archive names nobody; Escape at the root of the tab goes nowhere; a hidden archive list does not decide what is loaded in advance |
| U2 | `packages/ChatListUI/Sources/ChatListUI/PeersListController.swift` | No back button when the archive is the root of its tab; the archive asks first when it is locked |
| U2 | `packages/ChatListUI/Sources/ChatListUI/TabBarLoomLibrary.swift`, `Loom/main.tabbar.loom` | A grey number for a tab (`isQuiet`, `quietBadge`), and a way to remove it |
| U2 | `Telegram-Mac/ru.lproj/Localizable.strings`, `Telegram-Mac/en.lproj/Localizable.strings` | New keys, all begin with `Assistant.ArchivedChats.`, and `Assistant.Protected.Level.Archive` |

New files of ours in `packages/PasscodeUI/Sources/PasscodeUI/`: `BiometricPasscodeVault.swift`, `BiometricUnlock.swift`, `StrictTouchId.swift`, `PasscodeGuardSettings.swift`, and since L2 `FaceCheckLoomLibrary.swift`, `Loom/settings.face.loom`, `Loom/settings.face_test.loom`, and since L3 `FaceGuard.swift`, `FaceSettings.swift`, `FaceWatch.swift`, `FaceHistoryLoomLibrary.swift`, `UnlockRule.swift`, `PrivacyShield.swift`, `PrivacyCover.swift`, `Loom/passcode.shield.loom`, `Loom/settings.face_history.loom`. New in the app: `Telegram-Mac/packages-integration/hooks/PrivacyShieldInstall.swift`, `AssistantHooksInstall.swift` (S2). New packages: `packages/FaceCheck` and `packages/AssistantKit` (S2), both without Telegram imports. New scripts: `scripts/face-model.sh`, `scripts/face-model/`. New test: `FaceCheckFlowTests.swift`. Shared data key 1001 in the account manager belongs to us; check that Telegram does not start using it.

New in S3: `Telegram-Mac/packages-integration/hooks/AssistantArchiveMapping.swift` (turns Telegram's messages into records and fills in the filters; the tests in `scripts/assistant-core-tests` compile this file too), `scripts/assistant-core.patch`, which also adds one file to the core, `TelegramCore/Sources/State/AssistantMessageHook.swift`; in `packages/AssistantKit` the targets `ArchiveDatabase` (Objective-C, the only code that calls SQLCipher) and the files `ArchiveStore.swift`, `ArchiveFilter.swift`, `ArchivedMessage.swift`. Shared data key 1002 in the account manager belongs to us as well.

New in S4: `packages/AssistantUI` (the archive window `assistant.archive`, our settings `assistant.settings`, their library and `AssistantUIHooks`, which the app fills in), `packages/PasscodeUI/Sources/PasscodeUI/LockCheck.swift` (the finger or the passcode before a change that makes the protection weaker, now shared by the lock settings and the archive), `packages/LoomTelegram/Tests/LoomTelegramTests/AssistantArchiveFlowTests.swift`; in `packages/AssistantKit` the files `ArchiveEvent.swift`, `ArchiveDiff.swift` and `ArchivePreferences.swift`.

New in S5: `packages/AssistantKit/Sources/AssistantKit/ArchivePhotoFiles.swift`, `packages/AssistantUI/Sources/AssistantUI/Loom/assistant.photo.loom`, `scripts/assistant-core-tests/Tests/AssistantPhotoTests.swift`; for the chat `packages/AssistantUI/Sources/AssistantUI/AssistantChatRows.swift` (builds and merges the rows, also compiled by the core tests), `assistant.versions.loom`, `assistant.parts.loom`, `packages/ChatUI/Sources/ChatUI/ChatAssistantHooks.swift`, `packages/TelegramMediaImages/Sources/TelegramMediaImages/AssistantPhotos.swift`, `scripts/assistant-core-tests/Tests/AssistantChatRowsTests.swift`.

New in S6: in `packages/AssistantKit` the files `DealText.swift` (sums, cards and promises in a text), `DealWords.swift` (the lists of words), `RiskRules.swift` (the rules, the check before sending, unanswered questions), `AssistantRecords.swift` (answers to warnings in the archive file), `AssistantReminders.swift` (reminders in the same file), `NamedTime.swift` (a time named in a text, a month of the calendar), `DealTemplate.swift`; in `packages/AssistantUI` the files `AssistantDealReader.swift` and `AssistantRisks.swift` (both also compiled by the core tests), `AssistantWarningTexts.swift`, `AssistantPanelScreens.swift`, `AssistantPanelLoomLibrary.swift`, `assistant.panel.loom`, `assistant.remind.loom`, `assistant.sending.loom`, `assistant.calendar.loom`, `assistant.plan.loom`; in the app `Telegram-Mac/packages-integration/hooks/AssistantPanelInstall.swift` (panel, menus, reminders, calendar, scheduled messages). The core patch did not change.

New in S6b: `packages/AssistantUI/Sources/AssistantUI/Loom/assistant.exclude.loom` (the question before a chat is excluded) and `packages/AssistantKit/Tests/AssistantKitTests/ArchiveExclusionTests.swift`. No other file of Telegram changed, and the core patch is the same. The menu item of a chat comes through `ChatPluginHooks.chatMenu`, like the others.

New in S6c: in `packages/AssistantKit` the file `ServerClock.swift` (when the time of Telegram's servers may be trusted) and the tests `ArchiveRetentionTests.swift` and `ServerClockTests.swift`. No file of Telegram changed, and the core patch is the same.

New in P1a: `packages/ProtectedChats` (settings, closing rule, format of the list; no Telegram imports), `Telegram-Mac/packages-integration/hooks/ProtectedSpace.swift` (the space, its storage and the filter for calls; also compiled by the core tests) and `ProtectedChatsInstall.swift` (door, check, closing, menus), `packages/PasscodeUI/Sources/PasscodeUI/PasscodeCheck.swift` with `Loom/passcode.check.loom`, `packages/AssistantUI/Sources/AssistantUI/ProtectedChatsScreen.swift` with `Loom/assistant.protected.loom`, `packages/WidgetUI/Sources/WidgetUI/Loom/widget.protectedspace.loom`, and the tests `ProtectedChatsTests.swift`, `ProtectedSpaceTests.swift`, `ProtectedChatsFlowTests.swift`. The core tests now also compile Telegram's `HiddenChats` and the adapter of `HiddenSpaceUI` from their own folders. The core patch is the same.

New in P1b: `packages/HiddenChats/Sources/HiddenChats/LockedChats.swift` (which chats are locked, their links, the list without content; also compiled by the core tests), `packages/AssistantUI/Sources/AssistantUI/Loom/assistant.locked.loom` (the page), `packages/ChatListUI/Sources/ChatListUI/LockedRowsCheck.swift` (Debug only: looks for texts in the records of covered rows), and the tests `LockedChatsTests.swift` and `NavigationHoldTests.swift`. The gate, the page, the levels and the closing are in `ProtectedChatsInstall.swift`. The core patch is the same.

New in P1c: `packages/HiddenChats/Sources/HiddenChats/LockedMessages.swift` (a covered message, a covered quote, a history without closed chats; also compiled by the core tests) and `packages/ChatUI/Sources/ChatUI/ChatLockedMessages.swift` (the same for an open chat and its input). `LockedChats.isOpen` is set by the door, `closed` and `isClosed` answer whether the messages of a chat may be seen now. The core patch is the same.

New in P1d: `packages/HiddenChats/Sources/HiddenChats/ProgramChats.swift` (what programs may see, the chats closed on both levels, the old group and the direct messages of a channel; also compiled by the core tests), `packages/StarsUI/Sources/StarsUI/CoveredTransaction.swift`, `scripts/assistant-core-tests/LocalAgent` (a module with the name of the agents' module that asks the same question) and the tests `packages/LoomTelegramAPI/Tests/LoomTelegramAPITests/LockedChatReadsTests.swift`. `ProgramAccess` in `ProtectedChatsInstall.swift` holds what the hooks above call, and in a Debug build the check that asks every tool and every read of a plugin about a chat. The core patch is a new version: reverse the old one before preparing the core.

New in U1: `packages/ProtectedChats/Sources/ProtectedChats/QuietChatsSettings.swift` (the stored lists and the rule up to which message may be read; no Telegram imports), `packages/HiddenChats/Sources/HiddenChats/QuietChats.swift` (which chats are quiet, the list without number, author and text) and `QuietReader.swift` (what can be read in a chat or topic, the passes, the one click); both are also compiled by the core tests. `packages/AssistantUI/Sources/AssistantUI/QuietChatsScreen.swift` with `Loom/assistant.quiet.loom` (page, menus, questions). One reader per account is made in `AssistantHooksInstall.swift` (`QuietAccounts`). The core patch is the same, and `Telegram.xcodeproj` has no new line.

New in U2: `packages/HiddenChats/Sources/HiddenChats/LockedArchive.swift` (which chats are locked because they are in the archive, and which left it; also compiled by the core tests) and the tests `LockedArchiveTests.swift`. `ArchiveLock` in `ProtectedChatsSettings.swift` is the rule for chats that leave. `ArchiveTab` and everything about the door are in `ProtectedChatsInstall.swift`. The core patch is the same, and `Telegram.xcodeproj` has no new line.

`ChatPluginHooks.messageMenu`, `chatMenu`, `hasSidePanel` and `toggleSidePanel` are wrapped in `ArchiveRecorder.addMenus()`, called by `addAssistantMenus()`: first the items of the plugins, then ours. The menu above the chat list gets "Calendar" the same way. V1 adds its item to `menu(_:_:)` there. With a plugin that has a side panel, the button opens a menu with both.

The only place in our code that gives a message to Telegram is `schedule` in `AssistantPanelInstall.swift`: a scheduled message, after a click on "Schedule" in `assistant.plan.loom`. S8 has to keep it that way when it proves that suggestions cannot send.

### The hook in the core

`AssistantMessageHook.observer` is nil unless the switch is on, and then every inserted line is one check for nil. When it is set, it gets the transaction, the media cache (for deletions), the kind of change and the messages as they are stored **before** the change. It runs on Telegram's database queue inside the transaction, so it only copies and returns: no waiting, no throwing, no writing to Telegram's database. `AssistantHooksInstall.swift` is its only user.

`deleted` means that Telegram said so. `missing` means that Telegram did not find the message on the server after a long absence. A missing message can come back, so S4 and S5 have to check whether it is stored again before they call it deleted.

Paths that are left out on purpose:

| Path | Why |
|---|---|
| `applyUpdateMinAvailableMessage`, and the same cut in `UpdateCachedPeerData.swift` | "The history of this group up to here is hidden". Usually the user cleared it on the phone, and it can be the whole history of a large group at once |
| `applyStoredMessageConfirmation` (refreshed messages) and history fills that store over an existing message | Edits found only after more than about 10,000 missed events; rare, and there is no single place to catch them |
| The older half of `HistoryViewStateValidation.swift` | Runs only when Telegram's new sync core is off; on the Mac it is on by default |
| `_internal_deleteMessages`, `_internal_clearHistory` | They also serve the user's own deletions in this app |
| Secret chats, scheduled messages, quick replies, auto-delete | Never saved |

`scripts/assistant-core-tests` checks every inserted line against the real core with Telegram's own fake server, and every filter and kind of media with Telegram's real types, without an account or a network. Run it after each update of Telegram, once for each of the two sync paths (the first build takes about 5 minutes):

```bash
LEAN_SYNC_CORE=1 swift test --package-path scripts/assistant-core-tests
```

```bash
swift test --package-path scripts/assistant-core-tests
```

To change the patch: edit the files in the submodule, then make the diff against the state **after** Telegram's patch, because `HistoryViewStateValidation.swift` is changed by both. After an update of Telegram, `prepare-telegram-ios.sh` stops with an error if our patch no longer fits.

The project file, menu file, entitlements and `Info.plist` files cannot keep the marker, so this list is their only record.

## Local only, never commit
- `scripts/xcode27.sh apply` changes the deployment target in the project files, `packages/CallVideoLayer/Package.swift`, `packages/DustLayer/Package.swift` and files inside submodules. Run `scripts/xcode27.sh revert` before staging. It reports `TelegramCore/Package.swift` as "restore by hand"; that file is inside a submodule and is not committed.
- `scripts/prepare-telegram-ios.sh` patches `submodules/telegram-ios` with Telegram's patch and ours. Never commit changes inside the submodule.

## Planned

| Stage | File | Change | Upstream commits to the file in 90 days |
|---|---|---|---|
| S8 | `packages/ChatUI/.../ChatInputView.swift` | Show the strip without `/` | 13 |

## Merging a Telegram update

`master` is an exact copy of `upstream/master`, `main` is ours. Checked on 2026-12-29: `master` = `upstream/master` = `46a3378ec` (13.5.0), and `main` is that commit plus the pull requests 1 to 4.

### Steps

Steps 1 to 5 are rehearsed. Steps 6 and 7 are not: the rehearsal had no submodules and no build.

1. Look at what is new, and at the conflicts, without changing anything:

   ```bash
   git fetch upstream && git log --oneline master..upstream/master && git merge-tree --write-tree --name-only --messages main upstream/master | grep CONFLICT
   ```

   The same command with `upstream/loom`, Telegram's development branch, shows early what a later release may bring.
2. Move the copy: `git fetch upstream master:master`. Push it with `git push origin master` after the user agrees.
3. Merge in a temporary worktree, because the local Xcode 27 changes in the main folder would block it. It takes 211 MB and 6 seconds, and needs no submodules:

   ```bash
   GIT_LFS_SKIP_SMUDGE=1 git worktree add -b merge/<date> <folder outside the project> main
   ```

   Then run `git merge master` in that folder.
4. Solve the conflicts. The rule: take Telegram's new text and put our lines (`ASSISTANT-HOOK` and the list above) back into it.
   - `Localizable.strings` is UTF-16, so git calls it binary and always reports a conflict. Our part is only new keys, so both sides are kept (run in the worktree, with `T` set to an empty temporary folder):

     ```bash
     S=Telegram-Mac/en.lproj/Localizable.strings
     for i in 1 2 3; do git show ":$i:$S" | iconv -f UTF-16 -t UTF-8 > "$T/$i"; done
     git merge-file -p --union "$T/2" "$T/1" "$T/3" > "$T/out"
     (printf '\377\376'; iconv -f UTF-8 -t UTF-16LE "$T/out") > "$S"
     plutil -lint "$S"
     ```

     If we ever change or remove one of Telegram's keys, look at that key by hand.
   - "Deleted by them, changed by us" means that Telegram moved the code. Find its new place and put the hook there. Never just accept the deletion: the hook disappears without an error.
5. Check, still without a build:
   - No conflict marks: `git grep -nE '^(<<<<<<<|>>>>>>>) '`.
   - No hook lost: compare `git grep -c ASSISTANT-HOOK -- . ':!docs'` with the same command on `main` (134 marks in 32 files after S4), then go through the table above for the files that cannot hold a mark.
   - No new target or service under Telegram's name. The first command must print nothing, the second only `LocalAgentHooksInstall.swift` (Dictator):

     ```bash
     grep -nE 'ru\.keepcoder|6N38VWS5BX' Telegram.xcodeproj/project.pbxproj Telegram-Mac/*.entitlements TelegramShare/*.entitlements packages/ApiCredentials/Sources/ApiCredentials/Config.swift
     git grep -nE '"[^"]*(ru\.keepcoder|6N38VWS5BX)' -- 'Telegram-Mac/*.swift' 'TelegramShare/*.swift' 'packages/*/Sources/*.swift'
     ```

   - New files that download, update or report something are never a conflict, so read their names: `git diff --diff-filter=A --name-only <old master> master -- Telegram-Mac packages`. The update of Loom screens and the crash report card came to us this way.
   - `plutil -lint Telegram.xcodeproj/project.pbxproj`, `python3 -B tools/l10n gen`, `python3 -B tools/lint-deps`.
6. Commit, remove the worktree, and in the main folder: `scripts/xcode27.sh revert`, `scripts/prepare-telegram-ios.sh --reverse`, `git switch merge/<date>`, `git submodule update --init --recursive`. Then prepare and build as in STATE.md. If `core-xprojects` or the submodules changed, `configure_frameworks.sh` runs again (about 20 minutes).
7. Run the tests of `AssistantKit`, `FaceCheck` and `PasscodeUI`, the screen tests of the lock, and try the lock by hand in a test profile. Then a pull request from `merge/<date>` into `main`.

### Rehearsal, 2026-12-29

Our changes were put on an older Telegram commit, then `46a3378ec` was merged into it.

| | From 2026-12-02 (`4c5b2955a`) | From 2026-11-18 (`38309ec95`) |
|---|---|---|
| Our stages in it | S1, L1, L2, L3, S2 | S1 and S2; the files of the lock that L1 to L3 change did not exist yet |
| Files of Telegram that we change / changed by Telegram since then | 46 / 30 | 46 / 38 |
| `git merge` itself | 1 s | 3 s |
| Conflicts | 18 files | 8 files, 6 places in the project file |
| Conflicts solved after | 44 s | 23 s |
| Result | the same as the real `main`, except the descriptions in `TelegramLibraries.json` | the same as the real `main`, except what belongs to L1 to L3 and to files that Telegram added later |

**The times are a lower limit, not a forecast.** They were solved by an AI session with a script, the right answer was already known from `main`, and there was no build and no test. A real update also needs a build (2.5 minutes when little changed, 10 minutes in full), perhaps 20 minutes for the frameworks, and the tests by hand.

Several weeks back is not possible for the lock: Telegram moved the lock to new files between 2026-11-30 and 2026-12-02. That is why there are two starting points.

| Conflict | Stage | How it was solved |
|---|---|---|
| `main.swift` | L3, S2 | Both sides kept: Telegram added its own line in the same place |
| `project.pbxproj` | S1, S2 | Telegram's text, our identifiers replaced in the whole file, our lines added again |
| `common.xcconfig`, `.gitignore`, `CLAUDE.md`, `MainMenu.xib` | S1 | Both sides kept, or our one word put back |
| `WidgetEngineInstall.swift` | S1 | Telegram's new call with our service name |
| `AppUpdateViewController.swift` | S1 | Telegram's new function, with our line that turns updates off moved into it |
| `Localizable.strings` | L1 to L3 | The command above |
| `TelegramLibraries.swift` | L1 to L3 | Telegram's text. The descriptions had moved to `TelegramLibraries.json`, and git did not say that ours were missing there |
| 8 files in `packages/PasscodeUI`, 3 flow tests | L1 to L3 | Telegram's text, our fields and functions added again |
| `lint-deps.allow.json` | L2 | Our line added again |

**What causes conflicts most often:**
1. The lock (L1 to L3): 14 of the 18 conflicts. We change the inside of Telegram's screens there.
2. `Localizable.strings`: every update (15 commits of Telegram in 90 days), but solved by one command.
3. `main.swift` and `project.pbxproj` (7 and 8 commits in 90 days): small, solved in seconds. The eight places that S2 needs in the project file caused no conflict from 2026-12-02 and four from 2026-11-18.
4. New files of ours (`FaceCheck`, `AssistantKit`, the hook files) never had a conflict. So new code belongs in our own packages, with one line in a file of Telegram.

### What comes next

`upstream/master` has nothing newer than our copy. But `upstream/loom` has moved far ahead (build 283875, we have 283726), and Telegram's releases are made from it. A trial merge with it on 2026-12-29, nothing kept, gave 55 conflicts: 20 files that we change are deleted or moved there, and 21 of our own files lie in a folder that moved. The reason is that `packages/PasscodeUI` went into `packages/FeatureScreensUI`, and the lock and the updater were split into other files. If the next release looks like this, L1 to L3 have to be fitted into the new lock by hand. That is far more work than in the rehearsal, so look at it with step 1 before S11, and expect the working day that S11 allows to be needed.
