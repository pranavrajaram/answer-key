import Messages

/// What a card in the chat is about. The card carries only a web address: the bubble
/// always loads the current numbers, and on a Mac clicking the card opens the website.
enum CardLink: Equatable {
    /// The number of options lets a bubble take its final height before the market has loaded.
    case market(UUID, options: Int)
    case stock(UUID)
    /// Opens the stock's page on the website, where the event can be voted on too.
    case event(UUID, stock: UUID)

    var url: URL {
        switch self {
        case .market(let id, let options):
            Backend.site.appending(path: "markets/\(id.uuidString.lowercased())")
                .appending(queryItems: [URLQueryItem(name: "options", value: "\(options)")])
        case .stock(let id):
            Backend.site.appending(path: "stocks/\(id.uuidString.lowercased())")
        case .event(let id, let stock):
            CardLink.stock(stock).url.appending(queryItems: [URLQueryItem(name: "event", value: id.uuidString.lowercased())])
        }
    }

    /// Card links come from other people's messages, so accept only a well-formed one.
    init?(_ url: URL?) {
        guard let url, url.host() == Backend.site.host(), url.pathComponents.count == 3,
              let id = UUID(uuidString: url.pathComponents[2])
        else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }

        switch url.pathComponents[1] {
        case "stocks":
            self = value("event").flatMap(UUID.init).map { .event($0, stock: id) } ?? .stock(id)
        case "markets":
            guard let count = value("options").flatMap(Int.init), (2...6).contains(count) else { return nil }
            self = .market(id, options: count)
        default:
            return nil
        }
    }
}

/// A card ready to send. People without the app see the title and detail.
struct Card {
    let link: CardLink
    let title: String
    let detail: String
}

extension Market {
    var card: Card {
        Card(link: .market(id, options: options.count), title: question,
             detail: zip(options, odds()).map { "\($0) \(percent($1))" }.joined(separator: " · "))
    }
}

extension Stock {
    var card: Card {
        Card(link: .stock(id), title: "$\(ticker) · \(priceText(price)) pts", detail: "Trade shares of \(name)")
    }

    func card(for event: LifeEvent) -> Card {
        Card(link: .event(event.id, stock: id), title: "\(name): \(event.title)",
             detail: "$\(ticker) · \(LifeEvent.effect(multiplier: event.multiplier, dividend: event.dividend)) if confirmed")
    }
}

extension MSMessage {
    /// Reusing a card's session moves that card to the bottom of the chat instead of adding a second one.
    @MainActor convenience init(card: Card, session: MSSession?) {
        self.init(session: session ?? MSSession())
        url = card.link.url
        summaryText = card.title

        let fallback = MSMessageTemplateLayout()
        fallback.caption = card.title
        fallback.subcaption = card.detail
        layout = MSMessageLiveLayout(alternateLayout: fallback)
    }
}
