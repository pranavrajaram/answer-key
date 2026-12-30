import Messages
import SwiftUI

/// The link between a market and its card in the chat.
/// The card carries only the market's web address: the bubble always loads the
/// current odds, and on a Mac clicking the card opens the website.
struct MarketLink: Equatable {
    let id: UUID
    /// Lets a bubble take its final height before the market has loaded.
    let optionCount: Int

    var url: URL {
        Backend.site.appending(path: "markets/\(id.uuidString.lowercased())")
            .appending(queryItems: [URLQueryItem(name: "options", value: "\(optionCount)")])
    }

    init(_ market: Market) {
        id = market.id
        optionCount = market.options.count
    }

    /// Card links come from other people's messages, so accept only a well-formed one.
    init?(_ url: URL?) {
        guard let url, url.host() == Backend.site.host(),
              url.pathComponents.count == 3, url.pathComponents[1] == "markets",
              let id = UUID(uuidString: url.pathComponents[2]),
              let count = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "options" })?.value.flatMap(Int.init),
              (2...6).contains(count)
        else { return nil }
        self.id = id
        optionCount = count
    }
}

extension MSMessage {
    /// Reusing a card's session moves that card to the bottom of the chat instead of adding a second one.
    @MainActor convenience init(market: Market, session: MSSession?) {
        self.init(session: session ?? MSSession())
        url = MarketLink(market).url
        summaryText = market.question

        // Shown to anyone who doesn't have the app.
        let fallback = MSMessageTemplateLayout()
        fallback.caption = market.question
        fallback.subcaption = zip(market.options, market.odds()).map { "\($0) \(percent($1))" }.joined(separator: " · ")
        layout = MSMessageLiveLayout(alternateLayout: fallback)
    }
}
