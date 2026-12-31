import Postbox
import TelegramCore

extension StarsContext.State.Transaction {
    func covered(_ closed: Set<PeerId>) -> StarsContext.State.Transaction {
        guard !media.isEmpty, let chat = paidMessageId?.peerId, closed.contains(chat) else { return self }
        return StarsContext.State.Transaction(
            flags: flags,
            id: id,
            count: count,
            date: date,
            peer: peer,
            title: title,
            description: description,
            photo: photo,
            transactionDate: transactionDate,
            transactionUrl: transactionUrl,
            paidMessageId: paidMessageId,
            giveawayMessageId: giveawayMessageId,
            media: [],
            subscriptionPeriod: subscriptionPeriod,
            starGift: starGift,
            floodskipNumber: floodskipNumber,
            starrefCommissionPermille: starrefCommissionPermille,
            starrefPeerId: starrefPeerId,
            starrefAmount: starrefAmount,
            paidMessageCount: paidMessageCount,
            premiumGiftMonths: premiumGiftMonths,
            adsProceedsFromDate: adsProceedsFromDate,
            adsProceedsToDate: adsProceedsToDate
        )
    }
}
