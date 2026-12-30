import XCTest

final class StockTests: XCTestCase {
    private let me = UUID(), friend = UUID()

    private func stock(base: Double = 10, slope: Double = 0.5, out: Int = 0, held: [(UUID, Int)] = [], trades: [(Double, TimeInterval)] = []) -> Stock {
        Stock(id: UUID(), ticker: "ALEX", basePrice: base, slope: slope, sharesOut: out, isTradable: true, createdAt: .distantPast, profiles: nil,
              holdings: held.map { Holding(userId: $0.0, shares: $0.1, profiles: nil) },
              trades: trades.map { Trade(id: UUID(), side: .buy, shares: 1, cost: 10, priceAfter: $0.0, createdAt: .now - $0.1, profiles: nil) }, events: [])
    }

    func testQuotesMatchTheDatabase() {
        // From buy_stock and sell_stock: 14 shares at base 10.3887 cost 194 plus a 2 point fee.
        XCTAssertEqual(stock(base: 10.3887).cost(buying: 14).total, 196)
        XCTAssertEqual(stock(base: 10.3887).cost(buying: 14).fee, 2)
        XCTAssertEqual(stock(base: 10.3887, out: 14).proceeds(selling: 14).total, 192)
        // Postgres rounds 10.5 down to 10 and 21.5 up to 22.
        XCTAssertEqual(stock(base: 10.25).cost(buying: 1).total, 10)
        XCTAssertEqual(stock(base: 21.25).cost(buying: 1).total, 22)
    }

    func testBuyingThenSellingNeverMakesPoints() {
        for out in 0..<20 {
            for count in 1...30 {
                let paid = stock(out: out).cost(buying: count).total
                XCTAssertLessThanOrEqual(stock(out: out + count).proceeds(selling: count).total, paid)
            }
        }
    }

    func testLargestPurchaseIsExactlyAffordable() {
        let s = stock(out: 3)
        for balance in [0, 11, 12, 100, 1000, 54_321] {
            let most = s.largestPurchase(balance: balance)
            XCTAssertLessThanOrEqual(s.cost(buying: most).total, balance)
            XCTAssertGreaterThan(s.cost(buying: most + 1).total, balance)
        }
        XCTAssertEqual(stock(base: 0, slope: 0).largestPurchase(balance: 0), Stock.largestTrade, "a worthless stock must not loop or overflow")
    }

    func testHoldingsAreWorthTheCurrentPrice() {
        let s = stock(out: 4, held: [(me, 3), (friend, 1)])
        XCTAssertEqual(s.price, 12)
        XCTAssertEqual(s.value(heldBy: me), 36)
        XCTAssertEqual(s.value(heldBy: nil), 0)
    }

    func testDayChangeIgnoresTodaysTrades() {
        XCTAssertNil(stock(trades: [(20, 60)]).dayChange)
        XCTAssertEqual(stock(out: 20, trades: [(5, 400_000), (16, 90_000), (30, 60)]).dayChange!, 0.25, accuracy: 1e-9)
    }

    func testHistoryRunsFromListingToNow() {
        XCTAssertEqual(stock(out: 4, trades: [(12, 60), (11, 120)]).history.map(\.price), [10, 11, 12, 12])
    }

    func testVotesAreCountedAndNamed() {
        func event(_ status: LifeEvent.Status, _ votes: [(UUID, String, Int)]) -> LifeEvent {
            LifeEvent(id: UUID(), type: "sick", label: "Got sick", multiplier: 0.5, dividend: 0, status: status, createdAt: .now, profiles: nil,
                      votes: votes.map { .init(userId: $0.0, vote: $0.2, profiles: Player(username: $0.1)) })
        }
        XCTAssertEqual(event(.pending, [(friend, "bob", 1)]).tally, "1 of 2 confirmed")
        XCTAssertEqual(event(.pending, [(friend, "bob", 1), (me, "al", -1)]).tally, "1 of 2 confirmed · 1 disputed")
        XCTAssertEqual(event(.applied, [(friend, "bob", 1), (me, "al", 1)]).tally, "Confirmed by al and bob")
        XCTAssertEqual(event(.pending, [(friend, "bob", 1)]).vote(of: me), nil)
        XCTAssertEqual(stock(out: 4).price(after: event(.pending, [])), 7, "10 x 0.5 + 4 x 0.5")
    }

    func testEffectsReadLikeTheWebsite() {
        XCTAssertEqual(LifeEvent.effect(multiplier: 1.15, dividend: 0), "+15%")
        XCTAssertEqual(LifeEvent.effect(multiplier: 0.7, dividend: 0), "−30%")
        XCTAssertEqual(LifeEvent.effect(multiplier: 1, dividend: 3), "No price change · 3 pts a share")
    }

    func testBrokenStocksAreLeftOut() throws {
        func row(_ ticker: String, base: String) -> String {
            #"{"id":"\#(UUID())","ticker":"\#(ticker)","base_price":\#(base),"slope":0.5,"shares_outstanding":0,"tradable":true,"created_at":"2030-01-01T00:00:00Z","profiles":null,"stock_holdings":[],"stock_trades":[],"stock_events":[]}"#
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let json = "[\(row("FINE", base: "10")),\(row("HUGE", base: "1e300"))]"
        XCTAssertEqual(try decoder.decode(Readable<Stock>.self, from: Data(json.utf8)).items.map(\.ticker), ["FINE"])
    }
}
