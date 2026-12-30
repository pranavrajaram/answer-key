import Foundation

struct Holding: Decodable, Hashable, Sendable {
    let userId: UUID
    let shares: Int
    let profiles: Player?

    enum CodingKeys: String, CodingKey {
        case shares, profiles
        case userId = "user_id"
    }
}

struct Trade: Decodable, Identifiable, Hashable, Sendable {
    enum Side: String, Decodable { case buy, sell }

    let id: UUID
    let side: Side
    let shares: Int
    /// Points paid or received, fee included.
    let cost: Int
    let priceAfter: Double
    let createdAt: Date
    let profiles: Player?

    enum CodingKeys: String, CodingKey {
        case id, side, shares, cost, profiles
        case priceAfter = "spot_after"
        case createdAt = "created_at"
    }
}

/// Something that happened to the person. It moves the price once two people confirm it.
struct LifeEvent: Decodable, Identifiable, Hashable, Sendable {
    enum Status: String, Decodable { case pending, applied, rejected }

    struct Vote: Decodable, Hashable, Sendable {
        let userId: UUID
        let vote: Int
        let profiles: Player?

        enum CodingKeys: String, CodingKey {
            case vote, profiles
            case userId = "user_id"
        }
    }

    /// Confirmations that apply an event, counting whoever logged it, or disputes that reject it. Same as confirm_event.
    static let votesNeeded = 2

    let id: UUID
    let type: String
    let label: String
    let multiplier: Double
    let dividend: Int
    let status: Status
    let createdAt: Date
    let profiles: Player?
    let votes: [Vote]

    enum CodingKeys: String, CodingKey {
        case id, type, label, multiplier, status, profiles
        case dividend = "dividend_per_share"
        case createdAt = "created_at"
        case votes = "stock_event_confirmations"
    }

    var title: String { "\(LifeEventPreset.emoji(for: type)) \(label)" }

    /// Who voted one way: 1 for confirmed, -1 for disputed.
    func voters(_ vote: Int) -> [String] { votes.filter { $0.vote == vote }.map { $0.profiles?.username ?? "unknown" }.sorted() }

    /// "1 of 2 confirmed · 1 disputed", or who decided it.
    var tally: String {
        switch status {
        case .pending:
            let disputes = voters(-1).count
            return "\(voters(1).count) of \(Self.votesNeeded) confirmed" + (disputes > 0 ? " · \(disputes) disputed" : "")
        case .applied: return "Confirmed by \(voters(1).formatted(.list(type: .and)))"
        case .rejected: return "Disputed by \(voters(-1).formatted(.list(type: .and)))"
        }
    }

    func vote(of user: UUID?) -> Int? { votes.first { $0.userId == user }?.vote }

    /// "+15% · 3 pts a share"
    static func effect(multiplier: Double, dividend: Int) -> String {
        let change = Int(((multiplier - 1) * 100).rounded())
        let price = change == 0 ? "No price change" : "\(change > 0 ? "+" : "−")\(abs(change))%"
        return dividend > 0 ? "\(price) · \(dividend) pts a share" : price
    }
}

/// One friend's stock with everything the app shows about it.
struct Stock: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let ticker: String
    let basePrice: Double
    let slope: Double
    let sharesOut: Int
    let isTradable: Bool
    let createdAt: Date
    let profiles: Player?
    let holdings: [Holding]
    let trades: [Trade]
    let events: [LifeEvent]

    enum CodingKeys: String, CodingKey {
        case id, ticker, slope, profiles
        case basePrice = "base_price"
        case sharesOut = "shares_outstanding"
        case isTradable = "tradable"
        case createdAt = "created_at"
        case holdings = "stock_holdings"
        case trades = "stock_trades"
        case events = "stock_events"
    }

    /// More than anyone could afford, and small enough that no price can overflow.
    static let largestTrade = 100_000

    var name: String { profiles?.username ?? "unknown" }
    var price: Double { basePrice + slope * Double(sharesOut) }

    /// The price if this event were applied now.
    func price(after event: LifeEvent) -> Double { basePrice * event.multiplier + slope * Double(sharesOut) }

    /// Events this player hasn't voted on yet.
    func eventsAwaiting(_ user: UUID?) -> [LifeEvent] {
        user == nil ? [] : events.filter { $0.status == .pending && $0.vote(of: user) == nil }
    }

    func shares(heldBy user: UUID?) -> Int { holdings.first { $0.userId == user }?.shares ?? 0 }

    func value(heldBy user: UUID?) -> Int { Int((Double(shares(heldBy: user)) * price).rounded()) }

    // MARK: Trading. Mirrors buy_stock and sell_stock, including how Postgres rounds halves.

    /// What buying costs, with the 1% fee. Every share bought raises the price of the next.
    func cost(buying count: Int) -> (total: Int, fee: Int) {
        let n = Double(count)
        let raw = basePrice * n + slope * n * (2 * Double(sharesOut) + n) / 2
        let fee = Self.fee(raw)
        return (Self.points(raw) + fee, fee)
    }

    /// What selling returns, after the 1% fee.
    func proceeds(selling count: Int) -> (total: Int, fee: Int) {
        let n = Double(count)
        let raw = max(0, basePrice * n + slope * n * (2 * Double(sharesOut) - n) / 2)
        let fee = Self.fee(raw)
        return (max(0, Self.points(raw) - fee), fee)
    }

    func largestPurchase(balance: Int) -> Int {
        var low = 0, high = Self.largestTrade
        while low < high {
            let middle = (low + high + 1) / 2
            if cost(buying: middle).total <= balance { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private static func points(_ value: Double) -> Int { Int(value.rounded(.toNearestOrEven)) }
    private static func fee(_ value: Double) -> Int { points(value * 100 / 10_000) }

    // MARK: Price history

    struct Point: Hashable {
        let date: Date
        let price: Double
    }

    /// Every stock lists at 10, then moves with each trade up to the price now.
    var history: [Point] {
        [Point(date: createdAt, price: 10)]
            + trades.sorted { $0.createdAt < $1.createdAt }.map { Point(date: $0.createdAt, price: $0.priceAfter) }
            + [Point(date: .now, price: price)]
    }

    /// Change since the last trade that is at least a day old, as on the website.
    var dayChange: Double? {
        let old = trades.filter { $0.createdAt <= .now.addingTimeInterval(-86_400) }.max { $0.createdAt < $1.createdAt }
        guard let old, old.priceAfter > 0 else { return nil }
        return price / old.priceAfter - 1
    }
}

/// Life events can multiply a price without limit, so check it before doing maths with it.
extension Stock {
    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        id = try row.decode(UUID.self, forKey: .id)
        ticker = try row.decode(String.self, forKey: .ticker)
        basePrice = try row.decode(Double.self, forKey: .basePrice)
        slope = try row.decode(Double.self, forKey: .slope)
        sharesOut = try row.decode(Int.self, forKey: .sharesOut)
        isTradable = try row.decode(Bool.self, forKey: .isTradable)
        createdAt = try row.decode(Date.self, forKey: .createdAt)
        profiles = try row.decodeIfPresent(Player.self, forKey: .profiles)
        holdings = try row.decode([Holding].self, forKey: .holdings)
        trades = try row.decode([Trade].self, forKey: .trades)
        events = try row.decode([LifeEvent].self, forKey: .events)

        guard basePrice >= 0, basePrice < 1e9, slope >= 0, slope < 1e6
        else { throw DecodingError.dataCorruptedError(forKey: .basePrice, in: row, debugDescription: "This stock's price is broken.") }
    }
}

func priceText(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

/// The life events the website offers. Keep in step with lib/stockEvents.ts.
struct LifeEventPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let emoji: String
    let multiplier: Double
    var dividend = 0

    static let all = [
        LifeEventPreset(id: "new_job", label: "New job", emoji: "🧑‍💼", multiplier: 1.15),
        LifeEventPreset(id: "promotion", label: "Promotion / raise", emoji: "📈", multiplier: 1.10),
        LifeEventPreset(id: "viral", label: "Went viral", emoji: "🚀", multiplier: 1.20),
        LifeEventPreset(id: "award", label: "Won an award", emoji: "🏆", multiplier: 1.12, dividend: 3),
        LifeEventPreset(id: "graduated", label: "Graduated", emoji: "🎓", multiplier: 1.08, dividend: 2),
        LifeEventPreset(id: "relationship", label: "New relationship", emoji: "❤️", multiplier: 1.05),
        LifeEventPreset(id: "sick", label: "Got sick", emoji: "🤒", multiplier: 0.95),
        LifeEventPreset(id: "failed", label: "Failed a class", emoji: "📉", multiplier: 0.90),
        LifeEventPreset(id: "breakup", label: "Breakup", emoji: "💔", multiplier: 0.92),
        LifeEventPreset(id: "arrested", label: "Got arrested", emoji: "🚔", multiplier: 0.70),
    ]

    static func emoji(for type: String) -> String {
        type == "custom" ? "✏️" : all.first { $0.id == type }?.emoji ?? "📰"
    }
}
