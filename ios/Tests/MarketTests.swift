import XCTest

final class MarketTests: XCTestCase {
    private let me = UUID(), friend = UUID()

    private func market(q: [Double], bets: [(UUID, String, Int)] = [], sells: [Sale] = [], resolved: String? = nil, closesIn: TimeInterval = 60) -> Market {
        Market(id: UUID(), question: "?", options: ["Yes", "No"], qValues: q, b: 100, closesAt: .now + closesIn, resolvedOption: resolved, profiles: nil,
               bets: bets.map { Bet(id: UUID(), userId: $0.0, option: $0.1, amount: $0.2, createdAt: .now, profiles: nil) }, sells: sells)
    }

    func testOddsMatchTheWebsite() {
        // lib/lmsr.ts: e^1 / (e^1 + e^0.5)
        XCTAssertEqual(market(q: [100, 50]).odds()[0], 0.6224593, accuracy: 1e-6)
        XCTAssertEqual(market(q: [50, 50]).odds(adding: 50, to: "Yes")[0], 0.6224593, accuracy: 1e-6)
    }

    func testStartingOddsMatchTheWebsite() {
        // lib/lmsr.ts: probsToQValues([0.7, 0.2, 0.1], 100)
        let q = Market.startingQ(percents: [70, 20, 10], b: 100)
        for (value, expected) in zip(q, [124.1937344729377, -1.08256237659905, -70.39728043259359]) { XCTAssertEqual(value, expected, accuracy: 1e-6) }
        XCTAssertEqual(Market.startingQ(percents: [50, 50], b: 100), [50, 50])
        XCTAssertEqual(market(q: Market.startingQ(percents: [70, 30], b: 100)).odds()[0], 0.7, accuracy: 1e-9)
        XCTAssertEqual(Market.equalPercents(3), [34, 33, 33])
    }

    func testOddsStayFiniteForHugeMarkets() {
        XCTAssertEqual(market(q: [500_000, 0]).odds(), [1, 0])
    }

    func testPayoutSplitsThePotLikeResolveMarket() {
        let m = market(q: [50, 50], bets: [(friend, "Yes", 50), (friend, "No", 100)])
        XCTAssertEqual(m.payouts(for: "Yes", adding: 50, by: me), [me: 100, friend: 100])
        XCTAssertEqual(m.payouts(for: "Maybe"), [:])
        XCTAssertEqual(market(q: [50, 50], bets: [(me, "Yes", .max / 4), (friend, "Yes", .max / 4)]).payouts(for: "Yes")[me], .max / 4)
    }

    func testRoundingNeverCreatesOrLosesPoints() {
        // Two equal winners and 25 points: one gets 13, the other 12, never 24 or 26 in all.
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, high = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let m = market(q: [50, 50], bets: [(high, "Yes", 10), (low, "Yes", 10), (friend, "No", 5)])
        XCTAssertEqual(m.payouts(for: "Yes"), [low: 13, high: 12])
    }

    func testAMarketNobodyWonSaysSo() {
        let sold = [Sale(userId: me, option: "Yes", shares: 80, proceeds: 48)]
        XCTAssertEqual(market(q: [50, 50], bets: [(me, "Yes", 80)], sells: sold, resolved: "Yes").potSummary, "Nobody held Yes, so no payouts")
        XCTAssertEqual(market(q: [50, 50], bets: [(me, "Yes", 80)], resolved: "Yes").potSummary, "80 pts paid out")
        XCTAssertEqual(market(q: [50, 50], bets: [(me, "Yes", 80)]).potSummary, "80 pts in the pot")
    }

    func testSharesSubtractSalesAndIgnoreOtherPlayers() {
        let m = market(q: [50, 50], bets: [(me, "Yes", 50), (friend, "Yes", 70)], sells: [Sale(userId: me, option: "Yes", shares: 20, proceeds: 12)])
        XCTAssertEqual(m.shares(of: "Yes", heldBy: me), 30)
        XCTAssertEqual(m.shares(of: "Yes", heldBy: nil), 0)
    }

    func testBrokenMarketsAreLeftOut() throws {
        func row(_ question: String, q: String, b: String = "100", options: String = #"["Yes","No"]"#) -> String {
            #"{"id":"\#(UUID())","question":"\#(question)","options":\#(options),"q_values":\#(q),"b":\#(b),"closes_at":"2030-01-01T00:00:00Z","resolved_option":null,"profiles":null,"bets":[],"sells":[]}"#
        }
        let json = [row("fine", q: "[50,50]"), row("short", q: "[50]"), row("flat", q: "[50,50]", b: "0"), row("huge", q: "[1e300,0]"),
                    row("one", q: "[50]", options: #"["Yes"]"#), row("also fine", q: "[0,10]")].joined(separator: ",")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let markets = try decoder.decode(ReadableMarkets.self, from: Data("[\(json)]".utf8)).markets
        XCTAssertEqual(markets.map(\.question), ["fine", "also fine"])
    }

    func testSoldSharesLeaveThePot() {
        // me: bought 75 Yes, sold them all for 44. friend: 50 Yes and 100 No.
        let m = market(q: [50, 50], bets: [(me, "Yes", 75), (friend, "Yes", 50), (friend, "No", 100)],
                       sells: [Sale(userId: me, option: "Yes", shares: 75, proceeds: 44)])
        XCTAssertEqual(m.pot, 181)
        XCTAssertEqual(m.payouts(for: "Yes", adding: 50, by: me).values.reduce(0, +), 231)
    }

    func testTypedOddsStayInRange() {
        let typed = ["-9223372036854775808", "-1", "9223372036854775807", "99999999999999999999", "", "40"].map(Market.percent(typed:))
        XCTAssertEqual(typed, [0, 0, 100, 0, 0, 40])
    }

    func testBetLimitsMatchTheWebsite() {
        // components/BetPanel.tsx: 10 to 500 in steps of 10, up to the balance.
        XCTAssertEqual([-10, 0, 5, 10, 75, 500, 510].filter { Market.canBet($0, balance: 1000) }, [10, 500])
        XCTAssertEqual(Market.largestBet(balance: 95), 90)
        XCTAssertFalse(Market.canBet(0, balance: 5))
        XCTAssertFalse(Market.canBet(.max, balance: 1000))
    }

    func testStatus() {
        XCTAssertEqual(market(q: [0, 0]).status, .open)
        XCTAssertEqual(market(q: [0, 0], closesIn: -1).status, .awaitingResult)
        XCTAssertEqual(market(q: [0, 0], resolved: "Yes").status, .resolved)
    }
}
