import Foundation
import HiddenChats
import Postbox
import ProtectedChats
import SwiftSignalKit
import TelegramCore

enum ProtectedSpaceError: Error {
    case needsCheck
}

final class ProtectedSpaceSlot: HiddenChatsSpaceSlot {
    let index = HiddenChatsEntry.protectedSlot
    let directory = URL(fileURLWithPath: "/dev/null/protected-chats", isDirectory: true)
    private let account: PeerId
    private let store: ProtectedChatsStore
    private let needsCheck: ([PeerId]) -> Void

    init(account: PeerId, store: ProtectedChatsStore, needsCheck: @escaping ([PeerId]) -> Void) {
        self.account = account
        self.store = store
        self.needsCheck = needsCheck
    }

    private var chatsName: String {
        return "chats-u\(account.toInt64())"
    }

    func readPaddedSealedFile(name: String, label: String) -> Data? {
        if name == chatsName { return ProtectedChatsFile.data(store.chats(of: account).map { $0.toInt64() }) }
        return name.hasPrefix("prefs-u") ? Data([1]) : nil
    }

    func writePaddedSealedFile(_ data: Data, name: String, label: String) throws {
        guard name == chatsName, let chats = ProtectedChatsFile.chats(data) else { return }
        let taken = store.chats(of: account).filter { !chats.contains($0.toInt64()) }
        guard taken.allSatisfy({ store.mayTakeOut($0, of: account) }) else {
            DispatchQueue.main.async { [needsCheck] in needsCheck(taken) }
            throw ProtectedSpaceError.needsCheck
        }
        store.set(chats.map { PeerId($0) }, of: account)
    }

    func scrubFile(name: String) throws {
    }
}

final class ProtectedChatsStore {
    static let key = LockedChats.settingsKey

    private let accountManager: AccountManager<TelegramAccountManagerTypes>
    private let value = Atomic<ProtectedChatsSettings?>(value: nil)
    private let promise = Promise<ProtectedChatsSettings>()
    private let permitted = Atomic<Set<PeerId>>(value: [])

    init(_ accountManager: AccountManager<TelegramAccountManagerTypes>) {
        self.accountManager = accountManager
        let value = value
        promise.set(accountManager.transaction { transaction -> ProtectedChatsSettings in
            var settings = transaction.getSharedData(Self.key)?.get(ProtectedChatsSettings.self) ?? ProtectedChatsSettings()
            let hidden = transaction.getSharedData(HiddenChatsStorage.key)?.get(HiddenChatsSharedData.self) ?? HiddenChatsSharedData(entries: [])
            let stored = settings
            for account in settings.accountIds {
                let stillHidden = Set(hidden.settings(for: PeerId(account)).peerIds.map { $0.toInt64() })
                settings.set(settings.chats(of: account).filter(stillHidden.contains), of: account)
            }
            if settings != stored { transaction.updateSharedData(Self.key) { _ in PreferencesEntry(settings) } }
            return value.modify { $0 ?? settings } ?? settings
        })
    }

    static func view(_ accountManager: AccountManager<TelegramAccountManagerTypes>) -> Signal<ProtectedChatsSettings, NoError> {
        return accountManager.sharedData(keys: [key]) |> map { $0.entries[key]?.get(ProtectedChatsSettings.self) ?? ProtectedChatsSettings() }
    }

    var current: ProtectedChatsSettings? {
        return value.with { $0 }
    }

    var settings: Signal<ProtectedChatsSettings, NoError> {
        return promise.get()
    }

    func chats(of account: PeerId) -> [PeerId] {
        return (current?.chats(of: account.toInt64()) ?? []).map { PeerId($0) }
    }

    func locked(of account: PeerId) -> [PeerId] {
        return (current?.locked(of: account.toInt64()) ?? []).map { PeerId($0) }
    }

    func setLocked(_ chats: [PeerId], of account: PeerId) {
        change { $0.setLocked(chats.map { $0.toInt64() }, of: account.toInt64()) }
    }

    func set(_ chats: [PeerId], of account: PeerId) {
        change { $0.set(chats.map { $0.toInt64() }, of: account.toInt64()) }
    }

    func permit(_ chats: [PeerId], _ action: () -> Void) {
        _ = permitted.swap(Set(chats))
        action()
        _ = permitted.swap([])
    }

    func mayTakeOut(_ chat: PeerId, of account: PeerId) -> Bool {
        if permitted.with({ $0.contains(chat) }) { return true }
        guard let hidden = HiddenChatsStorage.cachedSettings(userId: account) else { return false }
        return !hidden.peerIds.contains(chat)
    }

    func change(_ change: (inout ProtectedChatsSettings) -> Void) {
        var before: ProtectedChatsSettings?
        let after = value.modify { settings in
            before = settings
            guard var settings else { return nil }
            change(&settings)
            return settings
        }
        guard let before, let after, before != after else { return }
        promise.set(.single(after))
        _ = accountManager.transaction { transaction in
            for account in Set(before.accountIds + after.accountIds) {
                let old = before.chats(of: account), new = after.chats(of: account)
                guard old != new else { continue }
                transaction.updateSharedData(HiddenChatsStorage.key) { entry in
                    let hidden = entry?.get(HiddenChatsSharedData.self) ?? HiddenChatsSharedData(entries: [])
                    return PreferencesEntry(hidden.updating(PeerId(account)) { settings in
                        settings.removing(old.filter { !new.contains($0) }.map { PeerId($0) }).adding(new.filter { !old.contains($0) }.map { PeerId($0) })
                    })
                }
            }
            transaction.updateSharedData(Self.key) { _ in PreferencesEntry(after) }
        }.start()
    }
}

func audibleCalls(_ states: Signal<[CallSessionRingingState], NoError>, _ account: Account, _ accountManager: AccountManager<TelegramAccountManagerTypes>) -> Signal<[CallSessionRingingState], NoError> {
    let silent = combineLatest(ProtectedChatsStore.view(accountManager), HiddenChatsContext.context(for: account).visibility) |> map { settings, visibility in
        Set(settings.chats(of: account.peerId.toInt64()).map { PeerId($0) }.filter { !visibility.allowsActivity(from: $0) })
    } |> distinctUntilChanged
    return combineLatest(states, silent) |> map { states, silent in states.filter { !silent.contains($0.peerId) } }
}
