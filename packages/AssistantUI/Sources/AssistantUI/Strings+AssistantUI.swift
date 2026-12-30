import Foundation
import Localization

enum L {
    enum assistant {
        static var archiveAfter: String { Localization.translate(key: "Assistant.Archive.After", hash: 0x51093f7bdf1647de) }
        static var archiveAll: String { Localization.translate(key: "Assistant.Archive.All", hash: 0x0b320c44d9358adf) }
        static var archiveBefore: String { Localization.translate(key: "Assistant.Archive.Before", hash: 0x010f8de4528cb8b4) }
        static var archiveDeleted: String { Localization.translate(key: "Assistant.Archive.Deleted", hash: 0x4785a9ef55b022d2) }
        static var archiveDeletions: String { Localization.translate(key: "Assistant.Archive.Deletions", hash: 0xf2d6c1047834bfa4) }
        static var archiveEdits: String { Localization.translate(key: "Assistant.Archive.Edits", hash: 0x175c3ff2bb0c6738) }
        static var archiveEmpty: String { Localization.translate(key: "Assistant.Archive.Empty", hash: 0x4e665993c240d2a8) }
        static var archiveGoToChat: String { Localization.translate(key: "Assistant.Archive.GoToChat", hash: 0x436d96b0d3cb15fa) }
        static var archiveGone: String { Localization.translate(key: "Assistant.Archive.Gone", hash: 0x2a0575ef613d1c7c) }
        static var archiveMark: String { Localization.translate(key: "Assistant.Archive.Mark", hash: 0xb7f4ad4b7bbbf1c9) }
        static var archiveMarked: String { Localization.translate(key: "Assistant.Archive.Marked", hash: 0x0147c889166c4d4c) }
        static var archiveMissing: String { Localization.translate(key: "Assistant.Archive.Missing", hash: 0x8a594ccaf6f0bda3) }
        static var archiveNothingFound: String { Localization.translate(key: "Assistant.Archive.NothingFound", hash: 0xcbff71657a9e470a) }
        static var archiveOff: String { Localization.translate(key: "Assistant.Archive.Off", hash: 0x906d8ad354be66b6) }
        static var archiveOneChat: String { Localization.translate(key: "Assistant.Archive.OneChat", hash: 0x9d7defc0b4ea785e) }
        static func archivePause(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Archive.Pause", hash: 0x603505043bf09a44, [p1, p2]) }
        static var archivePhotoNotSaved: String { Localization.translate(key: "Assistant.Archive.PhotoNotSaved", hash: 0x2cb9ebb80f9e09e0) }
        static var archivePhotoSmall: String { Localization.translate(key: "Assistant.Archive.PhotoSmall", hash: 0xb2bfd1e3e3da5027) }
        static var archiveProof: String { Localization.translate(key: "Assistant.Archive.Proof", hash: 0xa411ae7424d17880) }
        static var archiveSearch: String { Localization.translate(key: "Assistant.Archive.Search", hash: 0x8ad0560dc3179349) }
        static func archiveSent(_ p1: String) -> String { Localization.translate(key: "Assistant.Archive.Sent", hash: 0x11ea4d9b2d22cbac, [p1]) }
        static var archiveSettings: String { Localization.translate(key: "Assistant.Archive.Settings", hash: 0xe408f7c90f063896) }
        static var archiveShowAll: String { Localization.translate(key: "Assistant.Archive.ShowAll", hash: 0xd4886f01c905df3a) }
        static var archiveTitle: String { Localization.translate(key: "Assistant.ArchiveTitle", hash: 0x54a1c22c9cdc6012) }
        static var archiveUnreadable: String { Localization.translate(key: "Assistant.Archive.Unreadable", hash: 0x70ebbfd3853f8614) }
        static var archiveYou: String { Localization.translate(key: "Assistant.Archive.You", hash: 0xd107dfc0a654ab4d) }
        static func chatDeleted(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.Deleted", hash: 0x9369facaa10c8f47, [p1]) }
        static func chatDeletedEarlier(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.DeletedEarlier", hash: 0xfa350525e1f688fe, [p1]) }
        static func chatDeletedToday(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.DeletedToday", hash: 0x85b828d8fc02aa9f, [p1]) }
        static var chatHide: String { Localization.translate(key: "Assistant.Chat.Hide", hash: 0x603b08896d91043e) }
        static func chatMissing(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.Missing", hash: 0x107cef977f4acc14, [p1]) }
        static func chatMissingEarlier(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.MissingEarlier", hash: 0x35f02cd6426c7a02, [p1]) }
        static func chatMissingToday(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.MissingToday", hash: 0xe26f73909c9758e6, [p1]) }
        static func chatNotSaved(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.NotSaved", hash: 0x7b5bcace990b3808, [p1]) }
        static var chatRemove: String { Localization.translate(key: "Assistant.Chat.Remove", hash: 0x9f88cce0b343d4a2) }
        static var chatRemoveInfo: String { Localization.translate(key: "Assistant.Chat.RemoveInfo", hash: 0xd10d76288fba4b55) }
        static var chatShow: String { Localization.translate(key: "Assistant.Chat.Show", hash: 0x8f7e174a95bd6487) }
        static var chatVersions: String { Localization.translate(key: "Assistant.Chat.Versions", hash: 0xb3cbc44bf34d5b5f) }
        static var settingsAllChats: String { Localization.translate(key: "Assistant.Settings.AllChats", hash: 0xdf77d4380f84eefe) }
        static var settingsChats: String { Localization.translate(key: "Assistant.Settings.Chats", hash: 0xc26dc1d80771fb9a) }
        static var settingsChooseChats: String { Localization.translate(key: "Assistant.Settings.ChooseChats", hash: 0x13e6afcd4e2fd54d) }
        static func settingsChosen(_ p1: String) -> String { Localization.translate(key: "Assistant.Settings.Chosen", hash: 0x80574a562559095b, [p1]) }
        static var settingsDelete: String { Localization.translate(key: "Assistant.Settings.Delete", hash: 0xea0144e740a5208e) }
        static var settingsDeleteInfo: String { Localization.translate(key: "Assistant.Settings.DeleteInfo", hash: 0xc122b181f1f212c1) }
        static var settingsInfo: String { Localization.translate(key: "Assistant.Settings.Info", hash: 0x55beba6692aee72c) }
        static var settingsKeep: String { Localization.translate(key: "Assistant.Settings.Keep", hash: 0xb481ec2292333124) }
        static func settingsKeepLess(_ p1: String) -> String { Localization.translate(key: "Assistant.Settings.KeepLess", hash: 0xc033c494593f6f16, [p1]) }
        static var settingsKeepLessButton: String { Localization.translate(key: "Assistant.Settings.KeepLessButton", hash: 0x98b689f6f7e211ca) }
        static var settingsPickChats: String { Localization.translate(key: "Assistant.Settings.PickChats", hash: 0x991360f0886a085f) }
        static var settingsSave: String { Localization.translate(key: "Assistant.Settings.Save", hash: 0xf22f2df8982d7785) }
        static var settingsShow: String { Localization.translate(key: "Assistant.Settings.Show", hash: 0x8d5970530ad42192) }
        static var settingsTitle: String { Localization.translate(key: "Assistant.Settings.Title", hash: 0x1012709a06ac5e80) }
        static var settingsTouchIdReason: String { Localization.translate(key: "Assistant.Settings.TouchIdReason", hash: 0x35ff941ec638160d) }
    }

    enum chat {
        static var contextCopyText: String { Localization.translate(key: "Chat.Context.CopyText", hash: 0x22eb243ba73cda50) }
        static var listContact: String { Localization.translate(key: "Chat.List.Contact", hash: 0x45b3bc682d95d5c9) }
        static var listGIF: String { Localization.translate(key: "Chat.List.GIF", hash: 0x9dc0a6b38d860c86) }
        static var listInstantVideo: String { Localization.translate(key: "Chat.List.InstantVideo", hash: 0xf156125e7b5e5ce2) }
        static var listMap: String { Localization.translate(key: "Chat.List.Map", hash: 0x527a711df029150e) }
        static var listPhoto: String { Localization.translate(key: "Chat.List.Photo", hash: 0x42988da95a3f7513) }
        static var listVideo: String { Localization.translate(key: "Chat.List.Video", hash: 0x11df520fbb8a6b5b) }
        static var listVoice: String { Localization.translate(key: "Chat.List.Voice", hash: 0x7b45047586818572) }
    }

    enum chatList {
        static var story: String { Localization.translate(key: "ChatList.Story", hash: 0x9282e78ae9813c4b) }
    }

    enum customAvatar {
        static var titleSticker: String { Localization.translate(key: "CustomAvatar.Title.Sticker", hash: 0xba254342dc4c4ae9) }
    }

    enum inputAttach {
        static var popoverFile: String { Localization.translate(key: "InputAttach.Popover.File", hash: 0x6c75544c32862edc) }
        static var popoverPoll: String { Localization.translate(key: "InputAttach.Popover.Poll", hash: 0x355fdfdedebe9578) }
    }

    enum navigation {
        static var close: String { Localization.translate(key: "Navigation.Close", hash: 0x0f8046ea7253d2de) }
    }

    enum newTodo {
        static var sectionChecklist: String { Localization.translate(key: "NewTodo.Section.Checklist", hash: 0xa67120d47d1e904a) }
    }

    enum peerMedia {
        static var media: String { Localization.translate(key: "PeerMedia.Media", hash: 0x3a1c7b5d172cf528) }
        static var music: String { Localization.translate(key: "PeerMedia.Music", hash: 0x605a2fe4ee1c9544) }
    }

    enum timer {
        static func months(_ p1: Int) -> String { Localization.translate(key: "Timer.Months_other", pluralHashes: .init(zeroHolder: 0xfa1d18c169255f03, zero: 0x3114e033f42a7ef1, one: 0x9b8ed332bb61cb4a, two: 0xce784e9968e9d4e4, few: 0xa0ecbe12faf77519, many: 0xd9706b35fd68f3c5, other: 0xbdf5813645e4fc1e), [p1]) }
    }
}
