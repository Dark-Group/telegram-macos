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
        static var archiveNotSaved: String { Localization.translate(key: "Assistant.Archive.NotSaved", hash: 0x6c623209e4c51c88) }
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
        static func archivedChatsCount(_ p1: String) -> String { Localization.translate(key: "Assistant.ArchivedChats.Count", hash: 0x0d542c3c313f9d77, [p1]) }
        static var archivedChatsLocked: String { Localization.translate(key: "Assistant.ArchivedChats.Locked", hash: 0x8cf0e0f7c522922a) }
        static var archivedChatsLockedInfo: String { Localization.translate(key: "Assistant.ArchivedChats.LockedInfo", hash: 0x1332df252271bee2) }
        static var archivedChatsProtect: String { Localization.translate(key: "Assistant.ArchivedChats.Protect", hash: 0x1db790953b3412a8) }
        static var archivedChatsProtectInfo: String { Localization.translate(key: "Assistant.ArchivedChats.Protect.Info", hash: 0x3df642b007421749) }
        static var archivedChatsTab: String { Localization.translate(key: "Assistant.ArchivedChats.Tab", hash: 0xaa1bfddca3e0a93c) }
        static var archivedChatsTabInfo: String { Localization.translate(key: "Assistant.ArchivedChats.Tab.Info", hash: 0x3a93f29a56448d0d) }
        static var calendarAdd: String { Localization.translate(key: "Assistant.Calendar.Add", hash: 0x9c16ecc078551967) }
        static var calendarChange: String { Localization.translate(key: "Assistant.Calendar.Change", hash: 0x867457f380a105ad) }
        static var calendarInfo: String { Localization.translate(key: "Assistant.Calendar.Info", hash: 0x65ba63131564270d) }
        static var calendarNext: String { Localization.translate(key: "Assistant.Calendar.Next", hash: 0x36398272e5a81e42) }
        static var calendarNothing: String { Localization.translate(key: "Assistant.Calendar.Nothing", hash: 0x2168c1a250226ca3) }
        static var calendarPrevious: String { Localization.translate(key: "Assistant.Calendar.Previous", hash: 0x5a138e6985bf1415) }
        static var calendarRefused: String { Localization.translate(key: "Assistant.Calendar.Refused", hash: 0x613f68fd39d46975) }
        static var calendarReminder: String { Localization.translate(key: "Assistant.Calendar.Reminder", hash: 0xdcd03afa58873e8d) }
        static var calendarTitle: String { Localization.translate(key: "Assistant.Calendar.Title", hash: 0xad92e7c065e902d5) }
        static var calendarUntilAnswer: String { Localization.translate(key: "Assistant.Calendar.UntilAnswer", hash: 0x118c03b4c830e830) }
        static var calendarWillBeSent: String { Localization.translate(key: "Assistant.Calendar.WillBeSent", hash: 0x9a22325a54f28373) }
        static func chatDeleted(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.Deleted", hash: 0x9369facaa10c8f47, [p1]) }
        static func chatDeletedEarlier(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.DeletedEarlier", hash: 0xfa350525e1f688fe, [p1]) }
        static func chatDeletedToday(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.DeletedToday", hash: 0x85b828d8fc02aa9f, [p1]) }
        static var chatDontSave: String { Localization.translate(key: "Assistant.Chat.DontSave", hash: 0x6994e7f71ab52317) }
        static var chatHide: String { Localization.translate(key: "Assistant.Chat.Hide", hash: 0x603b08896d91043e) }
        static func chatMissing(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.Missing", hash: 0x107cef977f4acc14, [p1]) }
        static func chatMissingEarlier(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.MissingEarlier", hash: 0x35f02cd6426c7a02, [p1]) }
        static func chatMissingToday(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.MissingToday", hash: 0xe26f73909c9758e6, [p1]) }
        static func chatNotSaved(_ p1: String) -> String { Localization.translate(key: "Assistant.Chat.NotSaved", hash: 0x7b5bcace990b3808, [p1]) }
        static var chatRemove: String { Localization.translate(key: "Assistant.Chat.Remove", hash: 0x9f88cce0b343d4a2) }
        static var chatRemoveInfo: String { Localization.translate(key: "Assistant.Chat.RemoveInfo", hash: 0xd10d76288fba4b55) }
        static var chatSaveAgain: String { Localization.translate(key: "Assistant.Chat.SaveAgain", hash: 0x7c0ca058307a13cd) }
        static var chatShow: String { Localization.translate(key: "Assistant.Chat.Show", hash: 0x8f7e174a95bd6487) }
        static var chatVersions: String { Localization.translate(key: "Assistant.Chat.Versions", hash: 0xb3cbc44bf34d5b5f) }
        static var currencySum: String { Localization.translate(key: "Assistant.Currency.Sum", hash: 0x1f21fb18c20f7ca2) }
        static var dealTitle: String { Localization.translate(key: "Assistant.Deal.Title", hash: 0x76aa70379efb245f) }
        static var excludeAtOnce: String { Localization.translate(key: "Assistant.Exclude.AtOnce", hash: 0x6a604a03d038c370) }
        static var excludeBack: String { Localization.translate(key: "Assistant.Exclude.Back", hash: 0x8a70142fedbaae59) }
        static var excludeBox: String { Localization.translate(key: "Assistant.Exclude.Box", hash: 0xf8c957f1c0599135) }
        static var excludeConfirm: String { Localization.translate(key: "Assistant.Exclude.Confirm", hash: 0x90a218ad88d8dc73) }
        static var excludeConfirmAtOnce: String { Localization.translate(key: "Assistant.Exclude.ConfirmAtOnce", hash: 0xf254a05d92ad57cf) }
        static func excludeImportant(_ p1: String) -> String { Localization.translate(key: "Assistant.Exclude.Important", hash: 0x12bb58662502daa7, [p1]) }
        static var excludeLater: String { Localization.translate(key: "Assistant.Exclude.Later", hash: 0x90205c69849a5833) }
        static func excludeMore(_ p1: String) -> String { Localization.translate(key: "Assistant.Exclude.More", hash: 0x5b2a262deacf4d6e, [p1]) }
        static func excludePhotos(_ p1: String) -> String { Localization.translate(key: "Assistant.Exclude.Photos", hash: 0x9bc28966b51312d5, [p1]) }
        static func excludeRecords(_ p1: String) -> String { Localization.translate(key: "Assistant.Exclude.Records", hash: 0xc18cffaa09b909ba, [p1]) }
        static var excludeStaysMany: String { Localization.translate(key: "Assistant.Exclude.StaysMany", hash: 0xfd687f089114dca7) }
        static var excludeStaysOne: String { Localization.translate(key: "Assistant.Exclude.StaysOne", hash: 0xd842fe97c2c496c6) }
        static func excludeTitleMany(_ p1: String) -> String { Localization.translate(key: "Assistant.Exclude.TitleMany", hash: 0x99368753e333615b, [p1]) }
        static var excludeTitleOne: String { Localization.translate(key: "Assistant.Exclude.TitleOne", hash: 0x997e5a5c120ebc4d) }
        static var lockedChats: String { Localization.translate(key: "Assistant.Locked.Chats", hash: 0x19bcda782d6668dc) }
        static var lockedInfo: String { Localization.translate(key: "Assistant.Locked.Info", hash: 0xb502e67eeef0332f) }
        static var lockedLimits: String { Localization.translate(key: "Assistant.Locked.Limits", hash: 0xec8fe23b6ba8c3f8) }
        static var lockedMessage: String { Localization.translate(key: "Assistant.Locked.Message", hash: 0x9015530952734faf) }
        static var lockedOpen: String { Localization.translate(key: "Assistant.Locked.Open", hash: 0x5fc45f59844d7cca) }
        static var lockedRemove: String { Localization.translate(key: "Assistant.Locked.Remove", hash: 0xf7b1e9bbc9a3fa9a) }
        static var lockedTitle: String { Localization.translate(key: "Assistant.Locked.Title", hash: 0x568ee5fafa71aa27) }
        static var panelNoReminders: String { Localization.translate(key: "Assistant.Panel.NoReminders", hash: 0xdf8da951327d5433) }
        static var panelNoUnanswered: String { Localization.translate(key: "Assistant.Panel.NoUnanswered", hash: 0x2360a40c72b7be60) }
        static var panelNoWarnings: String { Localization.translate(key: "Assistant.Panel.NoWarnings", hash: 0x19601914bcf640ad) }
        static var panelNotSaved: String { Localization.translate(key: "Assistant.Panel.NotSaved", hash: 0x253ad02ab449dbe8) }
        static var panelReminders: String { Localization.translate(key: "Assistant.Panel.Reminders", hash: 0x0e1560973cf60801) }
        static var panelRemindersHere: String { Localization.translate(key: "Assistant.Panel.RemindersHere", hash: 0xede2523e2fc969b2) }
        static var panelShow: String { Localization.translate(key: "Assistant.Panel.Show", hash: 0x5a21d5054d8ff0bb) }
        static func panelSilenced(_ p1: String) -> String { Localization.translate(key: "Assistant.Panel.Silenced", hash: 0xf3606e1d431c89fd, [p1]) }
        static var panelSwitch: String { Localization.translate(key: "Assistant.Panel.Switch", hash: 0x4346ccf9feb0e826) }
        static var panelTitle: String { Localization.translate(key: "Assistant.Panel.Title", hash: 0x919a264b6d7cfa0f) }
        static var panelTurnOn: String { Localization.translate(key: "Assistant.Panel.TurnOn", hash: 0x13ad89ee7216ccf7) }
        static var panelUnanswered: String { Localization.translate(key: "Assistant.Panel.Unanswered", hash: 0xf8f9125b5e80f2b9) }
        static func panelWaitsForYou(_ p1: String) -> String { Localization.translate(key: "Assistant.Panel.WaitsForYou", hash: 0xce66c1cdfac40218, [p1]) }
        static var panelWarnings: String { Localization.translate(key: "Assistant.Panel.Warnings", hash: 0xd53eeee882546667) }
        static func panelYouWait(_ p1: String) -> String { Localization.translate(key: "Assistant.Panel.YouWait", hash: 0xa3500adbd80b5ae6, [p1]) }
        static var planChoose: String { Localization.translate(key: "Assistant.Plan.Choose", hash: 0xb4ceedb10d78e27a) }
        static var planFar: String { Localization.translate(key: "Assistant.Plan.Far", hash: 0x5d52fc7dc3260faa) }
        static var planInfo: String { Localization.translate(key: "Assistant.Plan.Info", hash: 0x9541d9a9d4ea59e4) }
        static var planLate: String { Localization.translate(key: "Assistant.Plan.Late", hash: 0x4a0187679b453074) }
        static var planMessage: String { Localization.translate(key: "Assistant.Plan.Message", hash: 0x9c68ce04109ed3e4) }
        static var planNotAllowed: String { Localization.translate(key: "Assistant.Plan.NotAllowed", hash: 0x41214022b733e700) }
        static var planPerson: String { Localization.translate(key: "Assistant.Plan.Person", hash: 0xa3b6a1fbbc1b9d42) }
        static var planRemind: String { Localization.translate(key: "Assistant.Plan.Remind", hash: 0xb22b8bc98c8cf26f) }
        static var planSaveReminder: String { Localization.translate(key: "Assistant.Plan.SaveReminder", hash: 0x258d3607217ea88e) }
        static var planSchedule: String { Localization.translate(key: "Assistant.Plan.Schedule", hash: 0xd41cd67d0fb11f2c) }
        static func planScheduled(_ p1: String) -> String { Localization.translate(key: "Assistant.Plan.Scheduled", hash: 0xbd01b1df7bd850fe, [p1]) }
        static var planSend: String { Localization.translate(key: "Assistant.Plan.Send", hash: 0xb0d08f9b88303563) }
        static var planTime: String { Localization.translate(key: "Assistant.Plan.Time", hash: 0x27a7474cb081ba1a) }
        static var planTitle: String { Localization.translate(key: "Assistant.Plan.Title", hash: 0x4d80008b2456882d) }
        static var promiseDelivery: String { Localization.translate(key: "Assistant.Promise.Delivery", hash: 0x86d9d9d3b5a55f12) }
        static var promiseGuarantee: String { Localization.translate(key: "Assistant.Promise.Guarantee", hash: 0x50ea1d02bc51e1e3) }
        static var promiseRefund: String { Localization.translate(key: "Assistant.Promise.Refund", hash: 0x828bdc6875bf18a6) }
        static var protectedChats: String { Localization.translate(key: "Assistant.Protected.Chats", hash: 0x342cce982d108b2e) }
        static var protectedClose: String { Localization.translate(key: "Assistant.Protected.Close", hash: 0xf87af35e01784d3d) }
        static var protectedCloseInfo: String { Localization.translate(key: "Assistant.Protected.Close.Info", hash: 0xa9343b52c8626218) }
        static var protectedEmpty: String { Localization.translate(key: "Assistant.Protected.Empty", hash: 0x428a88211574756a) }
        static var protectedInfo: String { Localization.translate(key: "Assistant.Protected.Info", hash: 0x59c3c1070926c2ef) }
        static var protectedLock: String { Localization.translate(key: "Assistant.Protected.Lock", hash: 0xd1e3bdf5da463ed6) }
        static var protectedNoPasscodeWarning: String { Localization.translate(key: "Assistant.Protected.NoPasscode.Warning", hash: 0x2643c50d48e94dd9) }
        static var protectedShow: String { Localization.translate(key: "Assistant.Protected.Show", hash: 0xd70eaeab3c8b6971) }
        static var protectedTakeOut: String { Localization.translate(key: "Assistant.Protected.TakeOut", hash: 0xb1aa98ddbbb666b3) }
        static var protectedTitle: String { Localization.translate(key: "Assistant.Protected.Title", hash: 0x5bcad0fb9f90fd9b) }
        static var quietChat: String { Localization.translate(key: "Assistant.Quiet.Chat", hash: 0x352068e99fc6b436) }
        static var quietDoneReads: String { Localization.translate(key: "Assistant.Quiet.Done.Reads", hash: 0xf861dea32a4f9ec0) }
        static var quietDoneSilent: String { Localization.translate(key: "Assistant.Quiet.Done.Silent", hash: 0x3ca804b9326e439f) }
        static var quietFirstReadsInfo: String { Localization.translate(key: "Assistant.Quiet.FirstReads.Info", hash: 0xc84ca16a22a4d3e4) }
        static var quietFirstReadsTitle: String { Localization.translate(key: "Assistant.Quiet.FirstReads.Title", hash: 0x3f631699a178e32c) }
        static var quietFirstSilentInfo: String { Localization.translate(key: "Assistant.Quiet.FirstSilent.Info", hash: 0x882de657daf20961) }
        static var quietFirstSilentTitle: String { Localization.translate(key: "Assistant.Quiet.FirstSilent.Title", hash: 0x0e4b0a4e6329861f) }
        static var quietInfo: String { Localization.translate(key: "Assistant.Quiet.Info", hash: 0x754dd521414c401f) }
        static var quietLevelOff: String { Localization.translate(key: "Assistant.Quiet.Level.Off", hash: 0x010b741849e7404c) }
        static var quietLevelReads: String { Localization.translate(key: "Assistant.Quiet.Level.Reads", hash: 0x8014216078dffb97) }
        static var quietLevelSilent: String { Localization.translate(key: "Assistant.Quiet.Level.Silent", hash: 0x38450f9095433677) }
        static var quietNew: String { Localization.translate(key: "Assistant.Quiet.New", hash: 0x57c0fe9f29bae205) }
        static var quietOK: String { Localization.translate(key: "Assistant.Quiet.OK", hash: 0x2f1ccc2bc923f3a7) }
        static var quietReadAll: String { Localization.translate(key: "Assistant.Quiet.ReadAll", hash: 0xe355a7dae263c4b3) }
        static var quietReadAllDone: String { Localization.translate(key: "Assistant.Quiet.ReadAll.Done", hash: 0xebcfe6ba7485dffb) }
        static func quietReadAllHeld(_ p1: String) -> String { Localization.translate(key: "Assistant.Quiet.ReadAll.Held", hash: 0x89fc6180aa44c211, [p1]) }
        static var quietReads: String { Localization.translate(key: "Assistant.Quiet.Reads", hash: 0x8ad7beb02a414a5d) }
        static var quietReadsInfo: String { Localization.translate(key: "Assistant.Quiet.Reads.Info", hash: 0x640f2fc4ed31fb96) }
        static var quietRemove: String { Localization.translate(key: "Assistant.Quiet.Remove", hash: 0x0d16c0d5c4c7bbcd) }
        static var quietSilent: String { Localization.translate(key: "Assistant.Quiet.Silent", hash: 0x9eb245c997d0e34b) }
        static var quietSilentInfo: String { Localization.translate(key: "Assistant.Quiet.Silent.Info", hash: 0x41461f1697b05c0c) }
        static func quietSmall(_ p1: String) -> String { Localization.translate(key: "Assistant.Quiet.Small", hash: 0xe747c04c691a399d, [p1]) }
        static var quietTitle: String { Localization.translate(key: "Assistant.Quiet.Title", hash: 0xbcf7d0278625e4da) }
        static var reminderDone: String { Localization.translate(key: "Assistant.Reminder.Done", hash: 0x9feb8e23c3409509) }
        static func reminderFromMessage(_ p1: String) -> String { Localization.translate(key: "Assistant.Reminder.FromMessage", hash: 0x9dc3342ce6fd56fa, [p1]) }
        static var reminderInAnHour: String { Localization.translate(key: "Assistant.Reminder.InAnHour", hash: 0xd51acab31febe69c) }
        static var reminderLater: String { Localization.translate(key: "Assistant.Reminder.Later", hash: 0x87781dbdfa3e624a) }
        static func reminderMark(_ p1: String) -> String { Localization.translate(key: "Assistant.Reminder.Mark", hash: 0xe23da9a9971f6ca3, [p1]) }
        static var reminderMenu: String { Localization.translate(key: "Assistant.Reminder.Menu", hash: 0x63f8713566e2dc92) }
        static var reminderNotAllowed: String { Localization.translate(key: "Assistant.Reminder.NotAllowed", hash: 0x957b5dc64acf1ae8) }
        static var reminderNote: String { Localization.translate(key: "Assistant.Reminder.Note", hash: 0x062a37cfa3f9847a) }
        static var reminderNotification: String { Localization.translate(key: "Assistant.Reminder.Notification", hash: 0xd94dfa0e452f6124) }
        static var reminderPickTime: String { Localization.translate(key: "Assistant.Reminder.PickTime", hash: 0x3cf0916994d2bf1b) }
        static func reminderSaved(_ p1: String) -> String { Localization.translate(key: "Assistant.Reminder.Saved", hash: 0xe372d1c7a338455f, [p1]) }
        static var reminderTitle: String { Localization.translate(key: "Assistant.Reminder.Title", hash: 0xc575b80d6087fcf9) }
        static func reminderTodayAt(_ p1: String) -> String { Localization.translate(key: "Assistant.Reminder.TodayAt", hash: 0x919d741a0dc4eb51, [p1]) }
        static func reminderTomorrowAt(_ p1: String) -> String { Localization.translate(key: "Assistant.Reminder.TomorrowAt", hash: 0x7ae5906243010c9d, [p1]) }
        static var reminderUntilAnswer: String { Localization.translate(key: "Assistant.Reminder.UntilAnswer", hash: 0xb9ff2f846675a7fd) }
        static func rulesCounts(_ p1: String, _ p2: String, _ p3: String) -> String { Localization.translate(key: "Assistant.Rules.Counts", hash: 0x626aa63cd24d363c, [p1, p2, p3]) }
        static var rulesInfo: String { Localization.translate(key: "Assistant.Rules.Info", hash: 0xddb6c07a97e94cd7) }
        static var rulesTitle: String { Localization.translate(key: "Assistant.Rules.Title", hash: 0x8e5e05b259f58add) }
        static var sendingBack: String { Localization.translate(key: "Assistant.Sending.Back", hash: 0xc0fb398bfa6bc0e0) }
        static func sendingCard(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Sending.Card", hash: 0x063f485bd300c11d, [p1, p2]) }
        static var sendingCardTitle: String { Localization.translate(key: "Assistant.Sending.CardTitle", hash: 0x2e265012572a3537) }
        static var sendingSend: String { Localization.translate(key: "Assistant.Sending.Send", hash: 0x49d30b92c285c6c3) }
        static func sendingSum(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Sending.Sum", hash: 0xa759c6f67acc0ae7, [p1, p2]) }
        static var sendingSumTitle: String { Localization.translate(key: "Assistant.Sending.SumTitle", hash: 0x94c4c9ebd0aced2a) }
        static var settingsAllChats: String { Localization.translate(key: "Assistant.Settings.AllChats", hash: 0xdf77d4380f84eefe) }
        static var settingsChats: String { Localization.translate(key: "Assistant.Settings.Chats", hash: 0xc26dc1d80771fb9a) }
        static var settingsChooseChats: String { Localization.translate(key: "Assistant.Settings.ChooseChats", hash: 0x13e6afcd4e2fd54d) }
        static func settingsChosen(_ p1: String) -> String { Localization.translate(key: "Assistant.Settings.Chosen", hash: 0x80574a562559095b, [p1]) }
        static var settingsDelete: String { Localization.translate(key: "Assistant.Settings.Delete", hash: 0xea0144e740a5208e) }
        static var settingsDeleteInfo: String { Localization.translate(key: "Assistant.Settings.DeleteInfo", hash: 0xc122b181f1f212c1) }
        static var settingsExcept: String { Localization.translate(key: "Assistant.Settings.Except", hash: 0xd6db32057b762585) }
        static var settingsExceptNobody: String { Localization.translate(key: "Assistant.Settings.ExceptNobody", hash: 0x7d5e36144c1d5d14) }
        static var settingsExcludeChats: String { Localization.translate(key: "Assistant.Settings.ExcludeChats", hash: 0x42b2b5201e4354b5) }
        static var settingsInfo: String { Localization.translate(key: "Assistant.Settings.Info", hash: 0x55beba6692aee72c) }
        static var settingsKeep: String { Localization.translate(key: "Assistant.Settings.Keep", hash: 0xb481ec2292333124) }
        static func settingsKeepLess(_ p1: String) -> String { Localization.translate(key: "Assistant.Settings.KeepLess", hash: 0xc033c494593f6f16, [p1]) }
        static var settingsKeepLessButton: String { Localization.translate(key: "Assistant.Settings.KeepLessButton", hash: 0x98b689f6f7e211ca) }
        static var settingsPickChats: String { Localization.translate(key: "Assistant.Settings.PickChats", hash: 0x991360f0886a085f) }
        static var settingsSave: String { Localization.translate(key: "Assistant.Settings.Save", hash: 0xf22f2df8982d7785) }
        static var settingsShow: String { Localization.translate(key: "Assistant.Settings.Show", hash: 0x8d5970530ad42192) }
        static var settingsTitle: String { Localization.translate(key: "Assistant.Settings.Title", hash: 0x1012709a06ac5e80) }
        static var settingsTouchIdReason: String { Localization.translate(key: "Assistant.Settings.TouchIdReason", hash: 0x35ff941ec638160d) }
        static func warningCardEarlier(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Warning.CardEarlier", hash: 0x86ad7aadf6e7eacc, [p1, p2]) }
        static func warningCardToday(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Warning.CardToday", hash: 0xd493d7fac1816791, [p1, p2]) }
        static func warningDeletedPromise(_ p1: String) -> String { Localization.translate(key: "Assistant.Warning.DeletedPromise", hash: 0x6fcb0d7324558079, [p1]) }
        static var warningDismiss: String { Localization.translate(key: "Assistant.Warning.Dismiss", hash: 0xbd93a09d2079cba2) }
        static var warningEditedAfterReply: String { Localization.translate(key: "Assistant.Warning.EditedAfterReply", hash: 0x794dc24aebff581c) }
        static var warningFalseAlarm: String { Localization.translate(key: "Assistant.Warning.FalseAlarm", hash: 0xb434cc410034a4d1) }
        static var warningHelped: String { Localization.translate(key: "Assistant.Warning.Helped", hash: 0x181f90a104af5f18) }
        static var warningMenu: String { Localization.translate(key: "Assistant.Warning.Menu", hash: 0x0ed182079394f87b) }
        static var warningPressure: String { Localization.translate(key: "Assistant.Warning.Pressure", hash: 0xa24209322f9df2ca) }
        static func warningPrice(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Warning.Price", hash: 0x177826c9c1cdcf3a, [p1, p2]) }
        static func warningPriceAfterReply(_ p1: String, _ p2: String) -> String { Localization.translate(key: "Assistant.Warning.PriceAfterReply", hash: 0x75d86e8497e555fd, [p1, p2]) }
        static func warningPromise(_ p1: String) -> String { Localization.translate(key: "Assistant.Warning.Promise", hash: 0xbcb013b67beee475, [p1]) }
        static var warningQuiet: String { Localization.translate(key: "Assistant.Warning.Quiet", hash: 0xde8af01c20338ce4) }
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

    enum plugins {
        static var sidePanelToggle: String { Localization.translate(key: "Plugins.SidePanelToggle", hash: 0xd749b3b4635f5c5b) }
    }

    enum timer {
        static func minutes(_ p1: Int) -> String { Localization.translate(key: "Timer.Minutes_other", pluralHashes: .init(zeroHolder: 0x60dca7bd1b58b59c, zero: 0x89a0565d8852bc1e, one: 0xcd31783c26ae6081, two: 0x1e2ba0bdc70b746f, few: 0x46b0c2a213e9cd49, many: 0xd6366cf5152b0f83, other: 0x70232a9f537f4be6), [p1]) }
        static func months(_ p1: Int) -> String { Localization.translate(key: "Timer.Months_other", pluralHashes: .init(zeroHolder: 0xfa1d18c169255f03, zero: 0x3114e033f42a7ef1, one: 0x9b8ed332bb61cb4a, two: 0xce784e9968e9d4e4, few: 0xa0ecbe12faf77519, many: 0xd9706b35fd68f3c5, other: 0xbdf5813645e4fc1e), [p1]) }
    }
}
