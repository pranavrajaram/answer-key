import SwiftUI

/// A stock's live card in the chat. Same limits as MarketBubble: taps only, one fixed height.
struct StockBubble: View {
    let id: UUID
    let openDrawer: () -> Void

    @State private var stock: Stock?
    @State private var side: Trade.Side?
    @State private var count = 1
    @State private var isTrading = false
    @State private var notice: String?
    @State private var isOffline = false
    private let session = Session.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Messages draws the app icon over this corner.
            Text(stock?.name ?? " ")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                .padding(.leading, 28)

            Button(action: openDrawer) {
                HStack(alignment: .firstTextBaseline) {
                    Text(stock.map { "$\($0.ticker)" } ?? (isOffline ? "Couldn't load. Trying again." : "Loading stock")).font(.headline)
                    Spacer()
                    if let stock {
                        ChangeLabel(change: stock.dayChange).font(.caption)
                        Text("\(priceText(stock.price)) pts").font(.headline).monospacedDigit().contentTransition(.numericText())
                    }
                }
                .lineLimit(1)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the full stock")

            Group {
                if let stock { PriceChart(history: stock.history) } else { Color.clear }
            }
            .frame(height: 64)

            HStack(spacing: 8) {
                sideButton(.buy, "Buy")
                sideButton(.sell, "Sell")
            }

            // The clear layer keeps this row's height while there is nothing in it yet.
            ZStack { Color.clear; footer.font(.footnote) }.frame(height: 36)
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 14, trailing: 14))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await keepFresh() }
    }

    private func sideButton(_ choice: Trade.Side, _ title: String) -> some View {
        let color: Color = choice == .buy ? .accent : .red
        return Button { choose(choice) } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(color.opacity(side == choice ? 0.38 : 0.14), in: .rect(cornerRadius: 10))
                .overlay { if side == choice { RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 2) } }
        }
        .buttonStyle(.plain)
        .disabled(isTrading || stock?.isTradable != true || (choice == .sell && session.account != nil && held == 0))
        .opacity(choice == .sell && session.account != nil && held == 0 ? 0.4 : 1)
        .accessibilityIdentifier("bubble-\(choice.rawValue)")
        .accessibilityAddTraits(side == choice ? .isSelected : [])
    }

    @ViewBuilder private var footer: some View {
        if let notice {
            Text(notice).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        } else if let stock, let side, !isOffline {
            let points = side == .buy ? stock.cost(buying: count).total : stock.proceeds(selling: count).total
            HStack(spacing: 6) {
                let fewer = steps(for: stock, side).last { $0 < count }, more = steps(for: stock, side).first { $0 > count }
                StepButton(symbol: "minus", label: "Fewer shares", isEnabled: fewer != nil && !isTrading) { count = fewer ?? count }
                Text("\(count)").font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 34)
                StepButton(symbol: "plus", label: "More shares", isEnabled: more != nil && !isTrading) { count = more ?? count }
                Spacer(minLength: 0)
                Button { trade(side, stock) } label: {
                    Text(isTrading ? "Trading…" : side == .buy ? "Buy for \(points)" : "Sell for \(points)").fontWeight(.semibold).lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint(side == .buy ? .accent : .red)
                .disabled(isTrading || count > largest(stock, side))
                .accessibilityIdentifier("bubble-trade")
            }
        } else if let stock {
            HStack {
                Text(isOffline ? "Can't refresh. The price may be old." : summary(of: stock)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Button("Details", action: openDrawer).buttonStyle(.borderless).fontWeight(.semibold).fixedSize()
            }
        }
    }

    private var held: Int { stock?.shares(heldBy: session.userID) ?? 0 }

    private func summary(of stock: Stock) -> String {
        if !stock.isTradable { return "Trading is paused" }
        return held > 0 ? "You hold \(held), worth \(stock.value(heldBy: session.userID)) pts" : "\(stock.sharesOut) shares out"
    }

    private func largest(_ stock: Stock, _ side: Trade.Side) -> Int {
        side == .buy ? stock.largestPurchase(balance: session.account?.balance ?? 0) : held
    }

    /// Amounts the buttons step through, ending on the most this player can trade.
    private func steps(for stock: Stock, _ side: Trade.Side) -> [Int] {
        let most = min(largest(stock, side), 100)
        return [1, 2, 3, 5, 10, 20, 50].filter { $0 < most } + (most > 0 ? [most] : [])
    }

    private func choose(_ choice: Trade.Side) {
        guard session.account != nil else { return openDrawer() }
        notice = nil
        side = side == choice ? nil : choice
        count = 1
    }

    private func trade(_ side: Trade.Side, _ stock: Stock) {
        isTrading = true
        Task {
            do {
                let shares = "\(count) \(count == 1 ? "share" : "shares")"
                switch side {
                case .buy: notice = "You bought \(shares) for \(try await Backend.buy(count, of: stock.id)) pts."
                case .sell: notice = "You sold \(shares) for \(try await Backend.sell(count, of: stock.id)) pts."
                }
            } catch {
                notice = error.localizedDescription
            }
            self.side = nil
            isTrading = false
            await reload()
            await session.refresh()
            try? await Task.sleep(for: .seconds(3))
            notice = nil
        }
    }

    private func reload() async {
        // A failed reload keeps the last price; the next pass tries again.
        do {
            stock = try await Backend.stock(id)
            isOffline = false
        } catch {
            if !Task.isCancelled { isOffline = true }
        }
    }

    private func keepFresh() async {
        while !Task.isCancelled {
            await reload()
            try? await Task.sleep(for: .seconds(4))
        }
    }
}
