import SwiftUI

/// The live card in the chat. Everyone's copy reloads while it is on screen, so
/// odds move for the whole group without anyone sending another message.
///
/// Messages allows only simple taps here, no keyboard, and sets the height once.
/// Every state below therefore takes the same space.
struct MarketBubble: View {
    let id: UUID
    let optionCount: Int
    let openDrawer: () -> Void

    @State private var market: Market?
    @State private var selected: String?
    @State private var stake = 50
    @State private var isBetting = false
    @State private var notice: String?
    @State private var isOffline = false
    private let session = Session.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Messages draws the app icon over this corner.
            Text(market?.profiles.map { "\($0.username) asks" } ?? " ")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                .padding(.leading, 28)

            Button(action: openDrawer) {
                Text(market?.question ?? (isOffline ? "Couldn't load this market. Trying again." : "Loading market"))
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true) // a Mac button would cut it to one line
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the full market")

            if let market {
                let odds = market.odds(adding: selected == nil ? 0 : stake, to: selected)
                ForEach(Array(market.options.enumerated()), id: \.offset) { index, option in
                    Button { choose(option, in: market) } label: {
                        OddsRow(option: option, odds: odds[index],
                                held: market.shares(of: option, heldBy: session.userID),
                                isSelected: selected == option, isWinner: market.resolvedOption == option)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBetting)
                }
            } else {
                ForEach(0..<optionCount, id: \.self) { _ in OddsRow(option: " ", odds: 0).redacted(reason: .placeholder) }
            }

            // The clear layer keeps this row's height while there is nothing in it yet.
            ZStack { Color.clear; footer.font(.footnote) }.frame(height: 36)
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 14, trailing: 14))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await keepFresh() }
    }

    @ViewBuilder private var footer: some View {
        if let notice {
            Text(notice).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        } else if let market, let selected, !isOffline {
            HStack(spacing: 6) {
                let less = Self.stakes.last { $0 < stake }, more = Self.stakes.first { $0 > stake && $0 <= balance }
                StepButton(symbol: "minus", label: "Bet less", isEnabled: less != nil && !isBetting) { stake = less ?? stake }
                Text("\(stake)").font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 34)
                StepButton(symbol: "plus", label: "Bet more", isEnabled: more != nil && !isBetting) { stake = more ?? stake }
                Spacer(minLength: 0)
                Button { bet(on: selected, in: market) } label: {
                    Text(isBetting ? "Betting…" : "Bet \(stake)").fontWeight(.semibold).lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBetting || stake > balance)
                .accessibilityIdentifier("bubble-bet")
            }
        } else if let market {
            HStack {
                Text(isOffline ? "Can't refresh. Odds may be old." : summary(of: market)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Button("Details", action: openDrawer).buttonStyle(.borderless).fontWeight(.semibold).fixedSize()
            }
        }
    }

    private static let stakes = [10, 20, 50, 100, 200, 500]
    private var balance: Int { session.account?.balance ?? 0 }

    private func summary(of market: Market) -> String {
        switch market.status {
        case .open: "\(market.pot) pts · closes \(market.closesAt.formatted(.relative(presentation: .numeric)))"
        case .awaitingResult: "\(market.pot) pts · needs a result"
        case .resolved: market.potSummary
        }
    }

    private func choose(_ option: String, in market: Market) {
        guard market.status == .open, session.account != nil else { return openDrawer() }
        notice = nil
        selected = selected == option ? nil : option
        stake = Self.stakes.last { $0 <= min(50, balance) } ?? 10
    }

    private func bet(on option: String, in market: Market) {
        isBetting = true
        Task {
            do {
                try await Backend.bet(stake, on: option, in: market.id)
                notice = "You bet \(stake) on \(option)."
            } catch {
                notice = error.localizedDescription
            }
            selected = nil
            isBetting = false
            await reload()
            await session.refresh()
            try? await Task.sleep(for: .seconds(3))
            notice = nil
        }
    }

    private func reload() async {
        // A failed reload keeps the last odds; the next pass tries again.
        do {
            let latest = try await Backend.market(id)
            if latest.status != .open { selected = nil }
            market = latest
            isOffline = false
        } catch {
            if !Task.isCancelled { isOffline = true }
        }
    }

    private func keepFresh() async {
        while !Task.isCancelled {
            await reload()
            if market?.status == .resolved { return }
            try? await Task.sleep(for: .seconds(4))
        }
    }
}
