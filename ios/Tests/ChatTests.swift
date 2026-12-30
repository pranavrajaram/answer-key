import XCTest

/// Drives the real Messages app against Tests/backend.sh. See ios/README.md.
@MainActor final class ChatTests: XCTestCase {
    private let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
    private let api = "http://127.0.0.1:54321"
    private let anonKey = ProcessInfo.processInfo.environment["ANON_KEY"] ?? ""

    override func setUp() async throws {
        try XCTSkipIf(anonKey.isEmpty, "Start Tests/backend.sh and pass TEST_RUNNER_ANON_KEY")
        continueAfterFailure = false
    }

    func testAWholeMarketInsideTheChat() async throws {
        openDrawer()
        try await signIn(as: "alice")

        // Send an existing market and bet on it inside the bubble.
        tap("Send to chat")
        sendStagedCard()
        let yes = messages.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes, 50%'")).firstMatch
        XCTAssert(yes.waitForExistence(timeout: 10), "the card is live in the chat")
        snapshot("1-card")
        yes.tap()
        snapshot("2-choosing")
        tap("bubble-bet")
        XCTAssert(messages.staticTexts["You bet 50 on Yes."].waitForExistence(timeout: 10))
        snapshot("3-bet")

        // Someone else bets; this bubble updates by itself.
        try await friendBets(100, on: "No")
        XCTAssert(text(containing: "150 pts").waitForExistence(timeout: 10), "a friend's bet shows up without touching anything")
        XCTAssert(messages.buttons.matching(NSPredicate(format: "label BEGINSWITH 'No, 62%'")).firstMatch.exists)
        snapshot("4-friend")

        // The bubble opens the full market.
        tap("Details")
        XCTAssert(text(containing: "150 pts in the pot").waitForExistence(timeout: 10))
        let friendsBet = messages.staticTexts["100 on No"]
        for _ in 0..<3 where !friendsBet.exists { messages.swipeUp() }
        XCTAssert(friendsBet.exists)
        snapshot("5-details")

        // Create a market and post it.
        openDrawer()
        tap("New market")
        let question = messages.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Will it rain'")).firstMatch
        XCTAssert(question.waitForExistence(timeout: 5))
        question.tap()
        messages.typeText("Is Carol late to dinner?")
        replace("Starting odds for Yes", with: "70")
        XCTAssertFalse(messages.buttons["Create"].isEnabled, "odds must total 100%")
        replace("Starting odds for No", with: "30")
        snapshot("6-new")
        tap("Create")
        sendStagedCard()
        XCTAssert(text(containing: "Is Carol late").waitForExistence(timeout: 10))
        XCTAssert(messages.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes, 70%'")).firstMatch.waitForExistence(timeout: 10))
        snapshot("7-created")
    }

    func testSellAndSettleFromTheDrawer() async throws {
        openDrawer()
        try await signIn(as: "carol") // anyone can settle, not only the creator
        tap("Will it snow in May?", orContaining: true)
        messages.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes,'")).firstMatch.tap()
        replace("Points", with: "75")
        XCTAssertFalse(messages.buttons["detail-bet"].isEnabled, "bets go up in tens, like the website")
        replace("Points", with: "80")
        XCTAssertEqual(messages.buttons["detail-bet"].label, "Bet 80 on Yes")
        tap("detail-bet")
        XCTAssert(messages.staticTexts["80 on Yes"].firstMatch.waitForExistence(timeout: 10))
        let sell = messages.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sell for'")).firstMatch
        XCTAssert(sell.waitForExistence(timeout: 10))
        snapshot("1-holding")
        sell.tap()
        tap("Sell for about", orContaining: true)
        XCTAssert(sell.waitForNonExistence(timeout: 10))
        let settle = messages.buttons["Yes won"]
        for _ in 0..<4 where !settle.isHittable { messages.swipeUp() }
        settle.tap()
        tap("End with no payouts") // the only winning shares were just sold
        XCTAssert(settle.waitForNonExistence(timeout: 10))
        XCTAssert(text(containing: "Nobody held Yes").waitForExistence(timeout: 10))
        snapshot("2-settled")
    }

    func testTradingAFriendsStock() async throws {
        openDrawer()
        try await signIn(as: "alice")
        tap("Stocks")
        XCTAssert(text(containing: "$BOB").waitForExistence(timeout: 10))
        snapshot("s1-list")

        // Send Bob's stock and buy it inside the bubble: shares cost 10.25, 10.75 and so on, rounded.
        tap("Send BOB to chat")
        sendStagedCard()
        tap("bubble-buy")
        tap("More shares")
        XCTAssertEqual(messages.buttons["bubble-trade"].label, "Buy for 21")
        snapshot("s2-buying")
        tap("bubble-trade")
        XCTAssert(messages.staticTexts["You bought 2 shares for 21 pts."].waitForExistence(timeout: 10))
        XCTAssert(text(containing: "You hold 2, worth 22 pts").waitForExistence(timeout: 10))
        snapshot("s3-holding")

        // A friend buys; the price in this bubble moves by itself.
        let stock = try await stockID("BOB")
        try await friendCalls("buy_stock", ["p_stock_id": stock, "p_shares": 4])
        XCTAssert(text(containing: "13.0 pts").waitForExistence(timeout: 10))

        // Sell one in the drawer, then log an event and have the friend confirm it.
        tap("Details")
        tap("Sell")
        XCTAssertEqual(messages.buttons["detail-trade"].label, "Sell 1 for 13 pts")
        snapshot("s4-detail")
        tap("detail-trade")
        XCTAssert(text(containing: "you hold 1").waitForExistence(timeout: 10))
        let log = messages.buttons["Log a life event"]
        for _ in 0..<4 where !log.isHittable { messages.swipeUp() }
        log.tap()
        snapshot("s5-event")
        tap("Log")

        // Logging offers a card, and the group votes on it in the chat.
        sendStagedCard()
        XCTAssert(text(containing: "12.5 → 14.0 pts").waitForExistence(timeout: 10), "10 x 1.15 + 5 x 0.5")
        XCTAssert(messages.buttons["Confirmed"].exists, "logging counts as confirming")
        XCTAssert(messages.staticTexts["1 of 2 confirmed"].exists)
        snapshot("s6-pending")
        try await friendCalls("confirm_event", ["p_event_id": try await pendingEvent(on: stock), "p_vote": 1])
        XCTAssert(messages.staticTexts["Confirmed by alice and bob"].waitForExistence(timeout: 10), "a friend's vote shows up without touching anything")
        XCTAssert(messages.staticTexts["now 14.0 pts"].exists)
        snapshot("s7-applied")
    }

    func testVotingOnAFriendsEvent() async throws {
        let stock = try await stockID("CARO")
        let event: [String: any Sendable] = ["p_stock_id": stock, "p_type": "arrested", "p_label": "Got arrested", "p_multiplier": 0.7, "p_dividend": 0]
        try await friendCalls("propose_event", event)
        openDrawer()
        try await signIn(as: "alice")
        tap("Stocks")
        XCTAssert(messages.staticTexts["Needs your vote"].waitForExistence(timeout: 10))
        snapshot("e1-waiting")

        // Share it and dispute it in the bubble. A second dispute rejects it.
        tap("Send event to chat")
        sendStagedCard()
        tap("Dispute")
        XCTAssert(messages.staticTexts["1 of 2 confirmed · 1 disputed"].waitForExistence(timeout: 10))
        snapshot("e2-disputed")
        try await friendCalls("confirm_event", ["p_event_id": try await pendingEvent(on: stock), "p_vote": -1], as: "carol")
        XCTAssert(messages.staticTexts["Disputed by alice and carol"].waitForExistence(timeout: 10))
        XCTAssert(messages.staticTexts["now 10.0 pts"].exists, "a rejected event leaves the price alone")
        snapshot("e3-rejected")

        // Vote straight from the list.
        try await friendCalls("propose_event", event)
        openDrawer()
        tap("Stocks")
        tap("Confirm")
        XCTAssert(messages.staticTexts["Needs your vote"].waitForNonExistence(timeout: 10))
        XCTAssert(messages.staticTexts["7.0"].waitForExistence(timeout: 10), "confirmed twice, so the price fell")
        snapshot("e4-voted")
    }

    // MARK: Messages

    private func openDrawer(landingOn title: String = "New market") {
        messages.terminate()
        messages.launch()
        for title in ["OK", "Continue"] where messages.buttons[title].waitForExistence(timeout: 1) { messages.buttons[title].tap() }
        if !messages.buttons["add"].waitForExistence(timeout: 2) { messages.cells.firstMatch.tap() }
        tap("add")
        let app = messages.descendants(matching: .any).matching(NSPredicate(format: "label == 'Answer Key'")).firstMatch
        _ = app.waitForExistence(timeout: 2)
        for _ in 0..<4 where !(app.exists && app.isHittable) { messages.swipeUp() }
        XCTAssert(app.exists, "Answer Key is in the + menu")
        app.tap()
        XCTAssert(messages.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch.waitForExistence(timeout: 10), "opens on \(title)")
    }

    private func sendStagedCard() {
        let send = messages.buttons.matching(NSPredicate(format: "identifier ==[c] 'sendButton' OR label ==[c] 'send'")).firstMatch
        XCTAssert(send.waitForExistence(timeout: 10))
        send.tap()
    }

    private func tap(_ name: String, orContaining partial: Bool = false) {
        let format = partial ? "label CONTAINS %@" : "label == %@ OR identifier == %@"
        let button = messages.buttons.matching(partial ? NSPredicate(format: format, name) : NSPredicate(format: format, name, name)).firstMatch
        XCTAssert(button.waitForExistence(timeout: 10), "missing button: \(name)")
        button.tap()
    }

    /// Types over a two-digit number.
    private func replace(_ field: String, with value: String) {
        let input = messages.textFields.matching(NSPredicate(format: "label == %@ OR placeholderValue == %@", field, field)).firstMatch
        XCTAssert(input.waitForExistence(timeout: 5), "missing field: \(field)")
        input.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        input.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + value)
    }

    private func text(containing part: String) -> XCUIElement {
        messages.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func snapshot(_ name: String) {
        // A runner script can turn these lines into screenshots.
        print("SHOT \(name)")
        Thread.sleep(forTimeInterval: 1)
    }

    // MARK: Players

    private func signIn(as player: String) async throws {
        if messages.buttons[player].waitForExistence(timeout: 3) { return }
        for other in ["alice", "bob", "carol"] where messages.buttons[other].exists {
            tap(other)
            tap("Sign out")
        }
        tap("Sign in")
        let email = messages.textFields["Email"]
        XCTAssert(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("\(player)@example.com")
        tap("Email me a code")
        let code = messages.textFields["Code"]
        XCTAssert(code.waitForExistence(timeout: 10))

        // Reading the email closes the app. It must come back asking for the code.
        openDrawer(landingOn: "Send a new code")
        XCTAssertEqual(email.value as? String, "\(player)@example.com")

        // And without the memory of it, a code still works.
        tap("Use a different email")
        email.tap()
        email.typeText(XCUIKeyboardKey.delete.rawValue.repeated(40) + "\(player)@example.com")
        tap("I already have a code")
        code.tap()
        code.typeText(try await emailedCode(for: player))
        snapshot("0-signin")
        messages.buttons.matching(NSPredicate(format: "label == 'Sign in'")).allElementsBoundByIndex.last!.tap()
        XCTAssert(messages.buttons[player].waitForExistence(timeout: 10), "signed in")
    }

    private func emailedCode(for player: String) async throws -> String {
        struct Inbox: Decodable { struct Mail: Decodable { let Snippet: String }; let messages: [Mail] }
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:54324/api/v1/search?limit=1&query=to:\(player)@example.com")!)
        let mail = try JSONDecoder().decode(Inbox.self, from: data).messages.first?.Snippet
        return String(try XCTUnwrap(mail?.firstMatch(of: /\d{6}/)).output)
    }

    private func friendBets(_ amount: Int, on option: String) async throws {
        let market = try await firstID("markets?select=id&question=like.*marathon*")
        try await friendCalls("place_bet", ["p_market_id": market, "p_option": option, "p_amount": amount])
    }

    private func stockID(_ ticker: String) async throws -> String { try await firstID("stocks?select=id&ticker=eq.\(ticker)") }

    private func pendingEvent(on stock: String) async throws -> String {
        try await firstID("stock_events?select=id&status=eq.pending&stock_id=eq.\(stock)")
    }

    private func firstID(_ query: String) async throws -> String {
        struct Row: Decodable { let id: String }
        var request = URLRequest(url: URL(string: "\(api)/rest/v1/\(query)")!)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        let (data, _) = try await URLSession.shared.data(for: request)
        return try XCTUnwrap(JSONDecoder().decode([Row].self, from: data).first).id
    }

    /// A friend does something from their own phone.
    private func friendCalls(_ function: String, _ params: [String: any Sendable], as friend: String = "bob") async throws {
        struct Token: Decodable { let access_token: String }
        let login = try await post("/auth/v1/token?grant_type=password", ["email": "\(friend)@example.com", "password": "password"])
        let token = try JSONDecoder().decode(Token.self, from: login).access_token
        _ = try await post("/rest/v1/rpc/\(function)", params, token: token)
    }

    private func post(_ path: String, _ body: [String: any Sendable], token: String? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: api + path)!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssert((200..<300).contains((response as! HTTPURLResponse).statusCode), String(decoding: data, as: UTF8.self))
        return data
    }
}

private extension String {
    func repeated(_ count: Int) -> String { String(repeating: self, count: count) }
}
