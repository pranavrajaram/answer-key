import SwiftUI

/// Everything about one stock: price, trading, life events, and who holds it.
struct StockDetail: View {
    let id: UUID
    let drawer: Drawer

    @State private var stock: Stock?
    @State private var side = Trade.Side.buy
    @State private var count: Int? = 1
    @State private var isBusy = false
    @State private var failure: String?
    @FocusState private var isTyping: Bool
    private let session = Session.shared

    var body: some View {
        List {
            if let stock {
                overview(stock)
                trading(stock)
                events(stock)
                holders(stock)
                trades(stock)
            } else if let failure {
                ContentUnavailableView("Couldn't load this stock", systemImage: "wifi.slash", description: Text(failure))
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(stock.map { "$\($0.ticker)" } ?? "Stock")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let stock {
                Button("Send to chat", systemImage: "arrow.up.circle.fill") { drawer.post(stock.card) }
            }
        }
        .refreshable { await load() }
        .task { await keepFresh() }
    }

    private func overview(_ stock: Stock) -> some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(stock.name).font(.headline).lineLimit(1)
                Spacer()
                ChangeLabel(change: stock.dayChange).font(.subheadline)
                Text("\(priceText(stock.price)) pts").font(.title3.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            }
            PriceChart(history: stock.history).frame(height: 120)
        } footer: {
            let held = stock.shares(heldBy: session.userID)
            Text("\(stock.sharesOut) shares out"
                + (held > 0 ? " · you hold \(held), worth \(stock.value(heldBy: session.userID)) pts" : "")
                + (failure == nil ? "" : "\nCan't refresh right now. This price may be old."))
        }
    }

    @ViewBuilder private func trading(_ stock: Stock) -> some View {
        if !stock.isTradable {
            Section { Text("Trading is paused for this stock.").foregroundStyle(.secondary) }
        } else if let account = session.account {
            let held = stock.shares(heldBy: account.id)
            let most = side == .buy ? stock.largestPurchase(balance: account.balance) : held
            let amount = count ?? 0
            let isValid = amount >= 1 && amount <= most
            let quote = isValid ? (side == .buy ? stock.cost(buying: amount) : stock.proceeds(selling: amount)) : (total: 0, fee: 0)
            Section {
                Picker("Buy or sell", selection: $side) {
                    Text("Buy").tag(Trade.Side.buy)
                    Text("Sell").tag(Trade.Side.sell)
                }
                .pickerStyle(.segmented)
                .onChange(of: side) { count = 1 }
                HStack {
                    TextField("Shares", value: $count, format: .number)
                        .keyboardType(.numberPad).focused($isTyping).font(.title3.weight(.semibold))
                        .onChange(of: isTyping) { if isTyping { drawer.expand() } }
                    ForEach([1, 5], id: \.self) { preset in
                        Button("\(preset)") { count = preset }.buttonStyle(.bordered).disabled(preset > most)
                    }
                    Button("Max") { count = most }.buttonStyle(.bordered).disabled(most == 0)
                }
                .listRowSeparator(.hidden)
                Button { trade(amount, of: stock) } label: {
                    Text(!isValid ? (side == .buy ? "Buy" : "Sell") : side == .buy ? "Buy \(amount) for \(quote.total) pts" : "Sell \(amount) for \(quote.total) pts")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(side == .buy ? .accent : .red)
                .disabled(!isValid || isBusy)
                .accessibilityIdentifier("detail-trade")
                .listRowSeparator(.hidden)
            } footer: {
                if side == .sell && held == 0 {
                    Text("You don't hold any shares of $\(stock.ticker).")
                } else if isValid {
                    Text("Includes a 1% fee (\(quote.fee) pts). You have \(account.balance) pts.")
                } else {
                    Text(side == .buy ? "You can afford up to \(most) shares with \(account.balance) pts." : "You can sell up to \(most).")
                }
            }
        } else {
            Section { Button("Sign in to trade") { drawer.show(.signIn) } }
        }
    }

    private func events(_ stock: Stock) -> some View {
        Section {
            ForEach(stock.events.sorted { $0.createdAt > $1.createdAt }) { event in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(LifeEventPreset.emoji(for: event.type)) \(event.label)").font(.subheadline.weight(.medium))
                    Text("\(LifeEvent.effect(multiplier: event.multiplier, dividend: event.dividend)) · by \(event.profiles?.username ?? "unknown")"
                        + (event.status == .pending ? " · \(event.confirmations) of \(LifeEvent.votesNeeded) confirmed" : event.status == .rejected ? " · rejected" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                    if event.status == .pending, session.account != nil {
                        HStack {
                            voteButton("Confirm", 1, on: event)
                            voteButton("Dispute", -1, on: event)
                        }
                    }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
            if session.account != nil {
                Button("Log a life event", systemImage: "plus") { drawer.show(.newEvent(stock.id)) }
            }
        } header: { Text("Life events") } footer: {
            Text("An event moves the price once \(LifeEvent.votesNeeded) people confirm it, counting whoever logged it.")
        }
    }

    private func voteButton(_ title: String, _ vote: Int, on event: LifeEvent) -> some View {
        let isMine = event.vote(of: session.userID) == vote
        return Button { run { try await Backend.vote(vote, on: event.id) } } label: {
            Text(isMine ? "\(title)\(vote == 1 ? "ed" : "d")" : title).font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(vote == 1 ? .accent : .red)
        .disabled(isBusy || isMine)
    }

    @ViewBuilder private func holders(_ stock: Stock) -> some View {
        let holders = stock.holdings.filter { $0.shares > 0 }.sorted { $0.shares > $1.shares }
        if !holders.isEmpty {
            Section("Holders") {
                ForEach(holders, id: \.userId) { holder in
                    LabeledContent(holder.profiles?.username ?? "unknown", value: "\(holder.shares)").font(.subheadline)
                }
            }
        }
    }

    @ViewBuilder private func trades(_ stock: Stock) -> some View {
        if !stock.trades.isEmpty {
            Section("Trades") {
                ForEach(stock.trades.sorted { $0.createdAt > $1.createdAt }.prefix(20)) { trade in
                    HStack {
                        Text(trade.profiles?.username ?? "unknown").fontWeight(.medium)
                        Text("\(trade.side == .buy ? "bought" : "sold") \(trade.shares) for \(trade.cost)").foregroundStyle(.secondary)
                        Spacer()
                        Text(trade.createdAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func trade(_ amount: Int, of stock: Stock) {
        run {
            switch side {
            case .buy: _ = try await Backend.buy(amount, of: stock.id)
            case .sell: _ = try await Backend.sell(amount, of: stock.id)
            }
            count = 1
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isBusy = true
        isTyping = false
        Task {
            do { try await action() } catch { drawer.failure = error.localizedDescription }
            await load()
            isBusy = false
        }
    }

    private func load() async {
        await reload()
        await session.refresh()
    }

    private func reload() async {
        do {
            stock = try await Backend.stock(id)
            failure = nil
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func keepFresh() async {
        await load()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(4))
            if !isBusy, !Task.isCancelled { await reload() }
        }
    }
}
