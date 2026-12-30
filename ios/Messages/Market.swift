import Foundation

struct Player: Decodable, Hashable, Sendable {
    let username: String
}

struct Bet: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let userId: UUID
    let option: String
    let amount: Int
    let createdAt: Date
    let profiles: Player?

    enum CodingKeys: String, CodingKey {
        case id, option, amount, profiles
        case userId = "user_id"
        case createdAt = "created_at"
    }
}

struct Sale: Decodable, Hashable, Sendable {
    let userId: UUID
    let option: String
    let shares: Int
    let proceeds: Int

    enum CodingKeys: String, CodingKey {
        case option, shares, proceeds
        case userId = "user_id"
    }
}

/// One market with everything the chat shows about it.
struct Market: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let question: String
    let options: [String]
    let qValues: [Double]
    let b: Double
    let closesAt: Date
    let resolvedOption: String?
    let profiles: Player?
    let bets: [Bet]
    let sells: [Sale]

    enum CodingKeys: String, CodingKey {
        case id, question, options, b, profiles, bets, sells
        case qValues = "q_values"
        case closesAt = "closes_at"
        case resolvedOption = "resolved_option"
    }

    enum Status { case open, awaitingResult, resolved }

    var status: Status {
        if resolvedOption != nil { return .resolved }
        return closesAt > .now ? .open : .awaitingResult
    }

    /// The q values that open a market at these percentages. Same as probsToQValues on the website.
    static func startingQ(percents: [Int], b: Double) -> [Double] {
        percents.map { b * log(Double($0 * percents.count) / 100) + b / 2 }
    }

    /// Whole percentages that add up to 100, with any remainder on the first.
    static func equalPercents(_ count: Int) -> [Int] {
        (0..<count).map { 100 / count + ($0 == 0 ? 100 % count : 0) }
    }

    /// Reads typed odds. Out-of-range numbers are pulled back so adding them up can't overflow.
    static func percent(typed text: String) -> Int { min(max(Int(text) ?? 0, 0), 100) }

    /// The most a player can bet at once. Same as the website's slider: 10 to 500, in tens.
    static func largestBet(balance: Int) -> Int { min(balance, 500) / 10 * 10 }

    static func canBet(_ amount: Int, balance: Int) -> Bool {
        amount >= 10 && amount <= largestBet(balance: balance) && amount % 10 == 0
    }

    /// Points left to pay out: sellers already took their share.
    var pot: Int { bets.reduce(0) { $0 + $1.amount } - sells.reduce(0) { $0 + $1.proceeds } }

    var potSummary: String {
        guard let resolvedOption else { return "\(pot) pts in the pot" }
        return payouts(for: resolvedOption).isEmpty ? "Nobody held \(resolvedOption), so no payouts" : "\(pot) pts paid out"
    }

    /// LMSR odds, optionally as they would stand after adding `amount` to one option.
    func odds(adding amount: Int = 0, to option: String? = nil) -> [Double] {
        let q = zip(options, qValues).map { $0 == option ? $1 + Double(amount) : $1 }
        let highest = q.max() ?? 0
        let weights = q.map { exp(($0 - highest) / b) }
        let total = weights.reduce(0, +)
        return weights.map { $0 / total }
    }

    /// What each winner collects. Mirrors resolve_market: the pot is split by shares still
    /// held, and points left over from rounding down go to the largest remainders.
    func payouts(for option: String, adding amount: Int = 0, by player: UUID? = nil) -> [UUID: Int] {
        var held: [UUID: Int] = [:]
        for bet in bets where bet.option == option { held[bet.userId, default: 0] += bet.amount }
        for sale in sells where sale.option == option { held[sale.userId, default: 0] -= sale.shares }
        if let player { held[player, default: 0] += amount }
        held = held.filter { $0.value > 0 }

        // Wide enough that no market, however large, can overflow.
        let total = Int128(pot + amount), winning = held.values.reduce(Int128(0)) { $0 + Int128($1) }
        let split = held.map { (player: $0, whole: total * Int128($1) / winning, remainder: total * Int128($1) % winning) }
            .sorted { ($1.remainder, $0.player.uuidString) < ($0.remainder, $1.player.uuidString) }
        let leftover = total - split.reduce(0) { $0 + $1.whole }
        return Dictionary(uniqueKeysWithValues: split.enumerated().map { ($1.player, Int($1.whole) + ($0 < leftover ? 1 : 0)) })
    }

    /// Shares a player can still sell. One point bet is one share.
    func shares(of option: String, heldBy user: UUID?) -> Int {
        let bought = bets.filter { $0.userId == user && $0.option == option }.reduce(0) { $0 + $1.amount }
        let sold = sells.filter { $0.userId == user && $0.option == option }.reduce(0) { $0 + $1.shares }
        return bought - sold
    }

    /// What selling returns at current odds. Mirrors sell_position.
    func proceeds(selling shares: Int, of option: String) -> Int {
        func cost(_ q: [Double]) -> Double {
            let highest = q.max() ?? 0
            return highest + b * log(q.reduce(0) { $0 + exp(($1 - highest) / b) })
        }
        let after = zip(options, qValues).map { $0 == option ? $1 - Double(shares) : $1 }
        return max(0, Int((cost(qValues) - cost(after)).rounded(.toNearestOrEven)))
    }
}

/// Any player can write a market row directly, so check the numbers before drawing them.
extension Market {
    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        id = try row.decode(UUID.self, forKey: .id)
        question = try row.decode(String.self, forKey: .question)
        options = try row.decode([String].self, forKey: .options)
        qValues = try row.decode([Double].self, forKey: .qValues)
        b = try row.decode(Double.self, forKey: .b)
        closesAt = try row.decode(Date.self, forKey: .closesAt)
        resolvedOption = try row.decodeIfPresent(String.self, forKey: .resolvedOption)
        profiles = try row.decodeIfPresent(Player.self, forKey: .profiles)
        bets = try row.decode([Bet].self, forKey: .bets)
        sells = try row.decode([Sale].self, forKey: .sells)

        guard (2...6).contains(options.count), qValues.count == options.count,
              qValues.allSatisfy({ abs($0) < 1e9 }), b > 0, b < 1e9
        else { throw DecodingError.dataCorruptedError(forKey: .qValues, in: row, debugDescription: "This market's odds are broken.") }
    }
}

/// A list that leaves out broken markets, so one can't hide the rest.
struct ReadableMarkets: Decodable {
    let markets: [Market]

    private struct Row: Decodable {
        let market: Market?
        init(from decoder: Decoder) { market = try? Market(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        markets = try [Row](from: decoder).compactMap(\.market)
    }
}

func percent(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0)))
}
