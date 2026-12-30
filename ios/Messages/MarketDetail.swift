import SwiftUI

/// Everything about one market: odds, betting, selling, who bet, and the result.
struct MarketDetail: View {
    let id: UUID
    let drawer: Drawer

    @State private var market: Market?
    @State private var selected: String?
    @State private var amount: Int? = 50
    @State private var selling: String?
    @State private var resolving: String?
    @State private var isBusy = false
    @State private var failure: String?
    @FocusState private var isTyping: Bool
    private let session = Session.shared

    var body: some View {
        List {
            if let market {
                odds(market)
                if market.status == .open { betting(market) }
                positions(market)
                if market.status != .resolved, session.account != nil { result(market) }
                history(market)
            } else if let failure {
                ContentUnavailableView("Couldn't load this market", systemImage: "wifi.slash", description: Text(failure))
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Market")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let market {
                Button("Send to chat", systemImage: "arrow.up.circle.fill") { drawer.post(market.card) }
            }
        }
        .refreshable { await load() }
        .task { await keepFresh() }
    }

    private func odds(_ market: Market) -> some View {
        Section {
            Text(market.question).font(.title3.weight(.semibold)).rowPaddingOnMac()
            let preview = market.odds(adding: selected == nil ? 0 : amount ?? 0, to: selected)
            ForEach(Array(market.options.enumerated()), id: \.offset) { index, option in
                Button { selected = selected == option ? nil : option } label: {
                    OddsRow(option: option, odds: preview[index],
                            held: market.shares(of: option, heldBy: session.userID),
                            isSelected: selected == option, isWinner: market.resolvedOption == option)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(market.status == .open && !isBusy)
            }
            .listRowSeparator(.hidden)
        } footer: {
            Text("\(market.potSummary) · by \(market.profiles?.username ?? "unknown") · "
                + (market.closesAt > .now ? "closes " : "closed ")
                + market.closesAt.formatted(date: .abbreviated, time: .shortened)
                + (failure == nil ? "" : "\nCan't refresh right now. These odds may be old."))
        }
    }

    @ViewBuilder private func betting(_ market: Market) -> some View {
        Section {
            if let account = session.account {
                HStack {
                    TextField("Points", value: $amount, format: .number)
                        .keyboardType(.numberPad).focused($isTyping).font(.title3.weight(.semibold))
                        .onChange(of: isTyping) { if isTyping { drawer.expand() } }
                    ForEach([50, 100], id: \.self) { preset in
                        Button("\(preset)") { amount = preset }.buttonStyle(.bordered).disabled(!Market.canBet(preset, balance: account.balance))
                    }
                    Button("Max") { amount = Market.largestBet(balance: account.balance) }.buttonStyle(.bordered).disabled(account.balance < 10)
                }
                .listRowSeparator(.hidden)
                let stake = amount ?? 0
                Button {
                    if let selected {
                        run { try await Backend.bet(stake, on: selected, in: market.id); self.selected = nil }
                    }
                } label: {
                    Text(selected.map { "Bet \(stake) on \($0)" } ?? "Pick an outcome above").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected == nil || !Market.canBet(stake, balance: account.balance) || isBusy)
                .accessibilityIdentifier("detail-bet")
            } else {
                Button("Sign in to bet") { drawer.show(.signIn) }
            }
        } footer: {
            if let account = session.account {
                if let selected, let amount, Market.canBet(amount, balance: account.balance) {
                    Text("You collect \(market.payouts(for: selected, adding: amount, by: account.id)[account.id] ?? 0) pts in total if \(selected) wins and nobody else bets or sells. You have \(account.balance).")
                } else {
                    Text("Bet 10 to 500, in tens. You have \(account.balance) pts.")
                }
            }
        }
    }

    @ViewBuilder private func positions(_ market: Market) -> some View {
        let held = market.options.filter { market.shares(of: $0, heldBy: session.userID) > 0 }
        if market.status == .open, !held.isEmpty {
            Section("Your bets") {
                ForEach(held, id: \.self) { option in
                    let shares = market.shares(of: option, heldBy: session.userID)
                    let proceeds = market.proceeds(selling: shares, of: option)
                    HStack {
                        Text("\(shares) on \(option)")
                        Spacer()
                        Button("Sell for \(proceeds)") { selling = option }.disabled(isBusy)
                    }
                    .confirmationDialog("Sell all \(shares) on \(option)?", isPresented: isShowing($selling, option), titleVisibility: .visible) {
                        Button("Sell for about \(proceeds) pts") {
                            run { try await Backend.sell(shares, of: option, in: market.id) }
                        }
                    }
                }
            }
        }
    }

    private func result(_ market: Market) -> some View {
        Section {
            ForEach(market.options, id: \.self) { option in
                Button("\(option) won") { resolving = option }
                    .disabled(isBusy)
                    .confirmationDialog("End this market with \(option) as the winner?", isPresented: isShowing($resolving, option), titleVisibility: .visible) {
                        Button(market.payouts(for: option).isEmpty ? "End with no payouts" : "Pay out \(market.pot) pts", role: .destructive) {
                            run { try await Backend.resolve(market.id, winner: option) }
                        }
                    } message: { Text((market.payouts(for: option).isEmpty ? "Nobody holds \(option), so nobody gets paid. " : "") + "This can't be undone.") }
            }
        } header: { Text("Settle") }
    }

    @ViewBuilder private func history(_ market: Market) -> some View {
        if !market.bets.isEmpty {
            Section("Bets") {
                ForEach(market.bets.sorted { $0.createdAt > $1.createdAt }) { bet in
                    HStack {
                        Text(bet.profiles?.username ?? "unknown").fontWeight(.medium)
                        Text("\(bet.amount) on \(bet.option)").foregroundStyle(.secondary)
                        Spacer()
                        Text(bet.createdAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func isShowing(_ choice: Binding<String?>, _ option: String) -> Binding<Bool> {
        Binding(get: { choice.wrappedValue == option }, set: { if !$0, choice.wrappedValue == option { choice.wrappedValue = nil } })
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
            let latest = try await Backend.market(id)
            if latest.status != .open { selected = nil }
            market = latest
            failure = nil
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func keepFresh() async {
        await load()
        while !Task.isCancelled, market?.status != .resolved {
            try? await Task.sleep(for: .seconds(4))
            if !isBusy, !Task.isCancelled { await reload() }
        }
    }
}
