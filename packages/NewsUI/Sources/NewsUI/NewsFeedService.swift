import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import HiddenChats

protocol NewsForYouFeedSource: AnyObject {
    var state: Signal<ForYouFeedContext.State, NoError> { get }
    func loadMore()
    func refresh()
    func removeChannel(_ peerId: EnginePeer.Id)
    func restoreChannel(_ peerId: EnginePeer.Id)
}

extension NewsForYouFeedSource {
    func removeChannel(_ peerId: EnginePeer.Id) {}
    func restoreChannel(_ peerId: EnginePeer.Id) {}
}

protocol NewsAddedFeedSource: AnyObject {
    var state: Signal<AddedFeedContext.State, NoError> { get }
    func loadNewer(force: Bool)
    func loadOlder()
    func jumpToNewest(completion: @escaping (Bool) -> Void)
    func revalidate()
    func reload()
    func markRead(upTo position: EngineFeedPosition)
    func markAllRead()
    func updateSources(_ sources: EngineFeedSourcesSettings)
}

extension NewsAddedFeedSource {
    func loadNewer() {
        self.loadNewer(force: false)
    }

    func updateSources(_ sources: EngineFeedSourcesSettings) {}
}

extension ForYouFeedContext: NewsForYouFeedSource {}
extension AddedFeedContext: NewsAddedFeedSource {}

private final class VisibleAddedFeedSource: NewsAddedFeedSource {
    private let feed: AddedFeedContext
    private let visibility: Signal<HiddenChatsVisibility, NoError>
    private let closed: Signal<Set<PeerId>, NoError> // ASSISTANT-HOOK

    init(feed: AddedFeedContext, visibility: Signal<HiddenChatsVisibility, NoError>, closed: Signal<Set<PeerId>, NoError>) { // ASSISTANT-HOOK
        self.feed = feed
        self.visibility = visibility
        self.closed = closed // ASSISTANT-HOOK
    }

    var state: Signal<AddedFeedContext.State, NoError> {
        return combineLatest(self.feed.state, self.visibility, self.closed) |> map { state, visibility, closed in // ASSISTANT-HOOK
            var state = state
            state.entries = state.entries.filter { visibility.isVisible($0.peerId) && !closed.contains($0.peerId) } // ASSISTANT-HOOK
            return state
        }
    }

    func loadNewer(force: Bool) {
        self.feed.loadNewer(force: force)
    }

    func loadOlder() {
        self.feed.loadOlder()
    }

    func jumpToNewest(completion: @escaping (Bool) -> Void) {
        self.feed.jumpToNewest(completion: completion)
    }

    func revalidate() {
        self.feed.revalidate()
    }

    func reload() {
        self.feed.reload()
    }

    func markRead(upTo position: EngineFeedPosition) {
        self.feed.markRead(upTo: position)
    }

    func markAllRead() {
        self.feed.markAllRead()
    }

    func updateSources(_ sources: EngineFeedSourcesSettings) {
        self.feed.updateSources(sources)
    }
}

private final class OpenForYouFeedSource: NewsForYouFeedSource { // ASSISTANT-HOOK
    private let feed: ForYouFeedContext
    private let closed: Signal<Set<PeerId>, NoError>

    init(_ feed: ForYouFeedContext, closed: Signal<Set<PeerId>, NoError>) {
        self.feed = feed
        self.closed = closed
    }

    var state: Signal<ForYouFeedContext.State, NoError> {
        return combineLatest(feed.state, closed) |> map { state, closed in
            var state = state
            state.items.removeAll { item in
                if case let .post(entry) = item { return closed.contains(entry.peerId) }
                return false
            }
            return state
        }
    }

    func loadMore() { feed.loadMore() }
    func refresh() { feed.refresh() }
    func removeChannel(_ peerId: EnginePeer.Id) { feed.removeChannel(peerId) }
    func restoreChannel(_ peerId: EnginePeer.Id) { feed.restoreChannel(peerId) }
}

protocol NewsFeedService: AnyObject {
    func makeForYouFeed() -> any NewsForYouFeedSource
    func makeAddedFeed() -> any NewsAddedFeedSource
    func resolveMessages(ids: [MessageId]) -> Signal<NewsResolvedMessages, NoError>
    func search(query: String, limit: Int32) -> Signal<[EngineFeedEntry]?, NoError>
    func interestCategories() -> Signal<EngineInterestCategories?, NoError>
    func setInterestCategories(ids: [Int32]) -> Signal<Never, NoError>
    func vote(_ vote: NewsPostVote, messageId: MessageId) -> Signal<Never, NoError>
    func reportEvent(_ action: EngineFeedAction, messageId: MessageId, surface: EngineFeedSurface, attribution: EngineFeedAttribution?, durationMs: Int32?, eventTime: Int32)
    func reportReadMetrics(peerId: PeerId, metrics: [TelegramMessageReadMetric]) -> Signal<Never, NoError>
    func feedSettings() -> Signal<EngineFeedSettings?, NoError>
    func refreshFeedSettings()
    func setSelectedTab(openAdded: Bool)
    func setForYouTranslation(language: String?, exceptions: [String])
    func translatePosts(ids: [MessageId], toLanguage: String)
    func hiddenChannels(query: String?, offset: String, limit: Int32) -> Signal<EngineFeedHiddenChannelsPage, EngineFeedSettingsError>
    func setChannelHidden(peerId: PeerId, hidden: Bool) -> Signal<Never, EngineFeedSettingsError>
    func refreshInterestCategories() -> Signal<Never, NoError>
}

extension NewsFeedService {
    func feedSettings() -> Signal<EngineFeedSettings?, NoError> { .single(nil) }
    func refreshFeedSettings() {}
    func setSelectedTab(openAdded: Bool) {}
    func setForYouTranslation(language: String?, exceptions: [String]) {}
    func translatePosts(ids: [MessageId], toLanguage: String) {}
    func hiddenChannels(query: String?, offset: String, limit: Int32) -> Signal<EngineFeedHiddenChannelsPage, EngineFeedSettingsError> { .fail(.generic) }
    func setChannelHidden(peerId: PeerId, hidden: Bool) -> Signal<Never, EngineFeedSettingsError> { .fail(.generic) }
    func refreshInterestCategories() -> Signal<Never, NoError> { .complete() }
}

func makeNewsFeedService(context: any AccountContextProtocol) -> any NewsFeedService {
    return EngineNewsFeedService(context: context)
}

private final class EngineNewsFeedService: NewsFeedService {
    private let context: any AccountContextProtocol

    init(context: any AccountContextProtocol) {
        self.context = context
    }

    func makeForYouFeed() -> any NewsForYouFeedSource {
        return OpenForYouFeedSource(self.context.engine.feed.forYouFeedContext(requestsHeld: false), closed: HiddenChatsContext.context(for: self.context.account).closed) // ASSISTANT-HOOK
    }

    func makeAddedFeed() -> any NewsAddedFeedSource {
        return VisibleAddedFeedSource(feed: self.context.engine.feed.addedFeedContext(filterId: 0, requestsHeld: false), visibility: HiddenChatsContext.context(for: self.context.account).visibility, closed: HiddenChatsContext.context(for: self.context.account).closed) // ASSISTANT-HOOK
    }

    func resolveMessages(ids: [MessageId]) -> Signal<NewsResolvedMessages, NoError> {
        let peerIds = Set(ids.map(\.peerId))
        let messages = self.context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.Messages(ids: Set(ids)))
        let peers = self.context.engine.data.subscribe(EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
        return combineLatest(messages, peers)
        |> map { messages, peers in
            NewsResolvedMessages(ids: ids, messages: messages.mapValues { $0._asMessage() }, peers: peers.compactMapValues { $0?._asPeer() })
        }
    }

    func search(query: String, limit: Int32) -> Signal<[EngineFeedEntry]?, NoError> {
        return combineLatest(self.context.engine.feed.searchForYouPosts(query: query, limit: limit), HiddenChatsContext.context(for: self.context.account).closed) |> map { posts, closed in posts?.filter { !closed.contains($0.peerId) } } // ASSISTANT-HOOK
    }

    func interestCategories() -> Signal<EngineInterestCategories?, NoError> {
        return self.context.engine.feed.interestCategories()
    }

    func setInterestCategories(ids: [Int32]) -> Signal<Never, NoError> {
        return self.context.engine.feed.setInterestCategories(ids: ids)
        |> `catch` { _ -> Signal<Never, NoError> in .complete() }
    }

    func vote(_ vote: NewsPostVote, messageId: MessageId) -> Signal<Never, NoError> {
        switch vote {
        case .like: return self.context.engine.feed.likePost(id: messageId)
        case .dislike: return self.context.engine.feed.dislikePost(id: messageId)
        }
    }

    func reportEvent(_ action: EngineFeedAction, messageId: MessageId, surface: EngineFeedSurface, attribution: EngineFeedAttribution?, durationMs: Int32?, eventTime: Int32) {
        self.context.engine.feed.reportEvent(peerId: messageId.peerId, messageId: messageId.id, action: action, surface: surface, attribution: attribution, durationMs: durationMs, eventTime: eventTime)
    }

    func reportReadMetrics(peerId: PeerId, metrics: [TelegramMessageReadMetric]) -> Signal<Never, NoError> {
        return self.context.engine.messages.reportPeerReadMetrics(peerId: peerId, metrics: metrics)
    }

    func feedSettings() -> Signal<EngineFeedSettings?, NoError> {
        return self.context.engine.feed.settings()
    }

    func refreshFeedSettings() {
        _ = self.context.engine.feed.refreshSettings().startStandalone()
    }

    func setSelectedTab(openAdded: Bool) {
        _ = self.context.engine.feed.setSelectedTab(openAdded: openAdded).startStandalone()
    }

    func setForYouTranslation(language: String?, exceptions: [String]) {
        _ = self.context.engine.feed.setForYouTranslation(toLanguage: language, doNotTranslateLanguages: exceptions).startStandalone()
    }

    func translatePosts(ids: [MessageId], toLanguage: String) {
        _ = self.context.engine.feed.translatePosts(ids: ids, toLanguage: toLanguage).startStandalone()
    }

    func hiddenChannels(query: String?, offset: String, limit: Int32) -> Signal<EngineFeedHiddenChannelsPage, EngineFeedSettingsError> {
        return self.context.engine.feed.hiddenChannels(query: query, offset: offset, limit: limit)
        |> castError(EngineFeedSettingsError.self)
        |> mapToSignal { page -> Signal<EngineFeedHiddenChannelsPage, EngineFeedSettingsError> in
            if let page {
                return .single(page)
            }
            return .fail(.generic)
        }
    }

    func setChannelHidden(peerId: PeerId, hidden: Bool) -> Signal<Never, EngineFeedSettingsError> {
        return self.context.engine.feed.setChannelHidden(peerId: peerId, hidden: hidden)
    }

    func refreshInterestCategories() -> Signal<Never, NoError> {
        return self.context.engine.feed.refreshInterestCategories()
    }
}
