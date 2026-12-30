import SwiftUI

struct StockList: View {
    let drawer: Drawer
    @State private var stocks: [Stock]?
    @State private var failure: String?
    @State private var isVoting = false
    private let session = Session.shared

    var body: some View {
        List {
            if let failure {
                ContentUnavailableView("Couldn't load stocks", systemImage: "wifi.slash", description: Text(failure))
            } else if let stocks {
                let waiting = stocks.flatMap { stock in stock.eventsAwaiting(session.userID).map { (stock: stock, event: $0) } }
                if !waiting.isEmpty {
                    Section("Needs your vote") {
                        ForEach(waiting, id: \.event.id) { stock, event in
                            EventRow(event: event, stock: stock, isBusy: isVoting, showsStock: true, drawer: drawer) { vote($0, on: event) }
                        }
                    }
                }
                Section {
                    ForEach(stocks) { row($0) }
                } footer: {
                    if let account = session.account {
                        Text("Your net worth is \(account.balance + stocks.reduce(0) { $0 + $1.value(heldBy: account.id) }) pts, counting your shares.")
                    }
                }
                if stocks.isEmpty { ContentUnavailableView("No stocks yet", systemImage: "chart.line.uptrend.xyaxis") }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ stock: Stock) -> some View {
        HStack {
            Button { drawer.path.append(.stock(stock.id)) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("$\(stock.ticker)").font(.subheadline.weight(.semibold))
                        let held = stock.shares(heldBy: session.userID)
                        Text(held > 0 ? "\(stock.name) · you hold \(held)" : stock.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(priceText(stock.price)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        ChangeLabel(change: stock.dayChange).font(.caption)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button("Send \(stock.ticker) to chat", systemImage: "arrow.up.circle.fill") { drawer.post(stock.card) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.title2)
        }
        .rowPaddingOnMac()
    }

    private func vote(_ vote: Int, on event: LifeEvent) {
        isVoting = true
        Task {
            do { try await Backend.vote(vote, on: event.id) } catch { drawer.failure = error.localizedDescription }
            await load()
            isVoting = false
        }
    }

    private func load() async {
        do {
            // Biggest movers first, then the most expensive. Same order as the website.
            stocks = try await Backend.stocks().sorted {
                (abs($0.dayChange ?? -1e9), $0.price) > (abs($1.dayChange ?? -1e9), $1.price)
            }
            failure = nil
        } catch {
            if stocks == nil, !Task.isCancelled { failure = error.localizedDescription }
        }
        await session.refresh()
    }
}
