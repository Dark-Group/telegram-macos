import HiddenChats
import Postbox
import TelegramCore

public func agentCanSee(_ peerId: PeerId, _ account: Account) -> Bool {
    return !HiddenChatsContext.context(for: account).current.hiddenPeerIds.contains(peerId)
}

public func agentGifts(_ account: Account) -> ProfileGiftsContext {
    return ProfileGiftsContext(account: account, peerId: account.peerId, limit: 20)
}
