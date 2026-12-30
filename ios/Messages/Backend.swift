import Foundation
import Observation
import Supabase

/// Talks to the same Supabase project as the website, as the signed-in player.
/// Row level security and the RPCs enforce the rules; nothing here is trusted.
enum Backend {
    static let site = URL(string: setting("SiteURL"))!

    private static let client = SupabaseClient(
        supabaseURL: URL(string: setting("SupabaseURL"))!,
        supabaseKey: setting("SupabaseAnonKey"),
        options: .init(auth: .init(emitLocalSessionAsInitialSession: true))
    )

    private static let marketColumns = "id, question, options, q_values, b, closes_at, resolved_option, "
        + "profiles(username), bets(id, user_id, option, amount, created_at, profiles(username)), "
        + "sells(user_id, option, shares, proceeds)"

    private static let stockColumns = "id, ticker, base_price, slope, shares_outstanding, tradable, created_at, "
        + "profiles!stocks_profile_id_fkey(username), stock_holdings(user_id, shares, profiles(username)), "
        + "stock_trades(id, side, shares, cost, spot_after, created_at, profiles(username)), "
        + "stock_events(id, type, label, multiplier, dividend_per_share, status, created_at, "
        + "profiles!stock_events_proposed_by_fkey(username), stock_event_confirmations(user_id, vote, profiles(username)))"

    private static func setting(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as! String
    }

    // MARK: Markets

    static func market(_ id: UUID) async throws -> Market {
        try await client.from("markets").select(marketColumns).eq("id", value: id).single().execute().value
    }

    static func unresolvedMarkets() async throws -> [Market] {
        let rows: Readable<Market> = try await client.from("markets").select(marketColumns)
            .is("resolved_option", value: nil)
            .order("closes_at")
            .execute().value
        return rows.items
    }

    static func createMarket(question: String, options: [String], percents: [Int], closesAt: Date) async throws -> Market {
        struct NewMarket: Encodable {
            let question: String, creator_id: UUID, options: [String]
            let q_values: [Double], b: Double, closes_at: Date
        }
        let b = 100.0
        let row = NewMarket(
            question: question, creator_id: try await client.auth.session.user.id, options: options,
            q_values: Market.startingQ(percents: percents, b: b), b: b, closes_at: closesAt
        )
        return try await client.from("markets").insert(row).select(marketColumns).single().execute().value
    }

    static func bet(_ amount: Int, on option: String, in market: UUID) async throws {
        struct Params: Encodable { let p_market_id: UUID, p_option: String, p_amount: Int }
        try await client.rpc("place_bet", params: Params(p_market_id: market, p_option: option, p_amount: amount)).execute()
    }

    static func sell(_ shares: Int, of option: String, in market: UUID) async throws {
        struct Params: Encodable { let p_market_id: UUID, p_option: String, p_shares: Int }
        try await client.rpc("sell_position", params: Params(p_market_id: market, p_option: option, p_shares: shares)).execute()
    }

    static func resolve(_ market: UUID, winner: String) async throws {
        struct Params: Encodable { let p_market_id: UUID, p_winning_option: String }
        try await client.rpc("resolve_market", params: Params(p_market_id: market, p_winning_option: winner)).execute()
    }

    // MARK: Stocks

    static func stock(_ id: UUID) async throws -> Stock {
        try await client.from("stocks").select(stockColumns).eq("id", value: id).single().execute().value
    }

    static func stocks() async throws -> [Stock] {
        let rows: Readable<Stock> = try await client.from("stocks").select(stockColumns).execute().value
        return rows.items
    }

    /// Returns the points paid, which can differ from the quote if someone traded first.
    static func buy(_ shares: Int, of stock: UUID) async throws -> Int {
        try await client.rpc("buy_stock", params: StockOrder(p_stock_id: stock, p_shares: shares)).execute().value
    }

    /// Returns the points received.
    static func sell(_ shares: Int, of stock: UUID) async throws -> Int {
        try await client.rpc("sell_stock", params: StockOrder(p_stock_id: stock, p_shares: shares)).execute().value
    }

    private struct StockOrder: Encodable { let p_stock_id: UUID, p_shares: Int }

    /// Returns the new event's id.
    static func logEvent(type: String, label: String, multiplier: Double, dividend: Int, on stock: UUID) async throws -> UUID {
        struct Params: Encodable { let p_stock_id: UUID, p_type: String, p_label: String, p_multiplier: Double, p_dividend: Int }
        return try await client.rpc("propose_event", params: Params(p_stock_id: stock, p_type: type, p_label: label, p_multiplier: multiplier, p_dividend: dividend)).execute().value
    }

    /// 1 confirms the event, -1 disputes it.
    static func vote(_ vote: Int, on event: UUID) async throws {
        struct Params: Encodable { let p_event_id: UUID, p_vote: Int }
        try await client.rpc("confirm_event", params: Params(p_event_id: event, p_vote: vote)).execute()
    }

    // MARK: Account

    /// Emails a code. Only existing players can sign in; accounts are created on the website.
    static func sendCode(to email: String) async throws {
        try await client.auth.signInWithOTP(email: email, shouldCreateUser: false)
    }

    static func signIn(email: String, code: String) async throws {
        try await client.auth.verifyOTP(email: email, token: code, type: .email)
    }

    static func signOut() async throws {
        try await client.auth.signOut(scope: .local)
    }

    static func account(_ id: UUID) async throws -> Account {
        try await client.from("profiles").select("id, username, points_balance").eq("id", value: id).single().execute().value
    }

    static var sessions: AsyncStream<UUID?> {
        AsyncStream { continuation in
            let task = Task {
                for await (_, session) in client.auth.authStateChanges { continuation.yield(session?.user.id) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct Account: Decodable, Equatable, Sendable {
    let id: UUID
    let username: String
    let balance: Int

    enum CodingKeys: String, CodingKey {
        case id, username
        case balance = "points_balance"
    }
}

/// The signed-in player, shared by the drawer and every bubble on screen.
@MainActor @Observable final class Session {
    static let shared = Session()

    private(set) var userID: UUID?
    private(set) var account: Account?
    @ObservationIgnored private var started = 0
    @ObservationIgnored private var shown = 0

    private init() {
        Task {
            for await id in Backend.sessions {
                userID = id
                if account?.id != id { account = nil }
                Task { await refresh() } // a slow load must not hold up a sign-out
            }
        }
    }

    func refresh() async {
        started += 1
        let turn = started
        guard let asked = userID, let latest = try? await Backend.account(asked) else { return }
        // While this loaded, the player may have signed out or a newer refresh may have finished.
        guard asked == userID, turn > shown else { return }
        account = latest
        shown = turn
    }
}
