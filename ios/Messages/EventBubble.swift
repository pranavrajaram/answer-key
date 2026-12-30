import SwiftUI

/// A life event's live card in the chat, for the group to vote on.
/// Same limits as MarketBubble: taps only, one fixed height.
struct EventBubble: View {
    let id: UUID
    let stockID: UUID
    let openDrawer: () -> Void

    @State private var stock: Stock?
    @State private var isVoting = false
    @State private var notice: String?
    @State private var isOffline = false
    private let session = Session.shared

    private var event: LifeEvent? { stock?.events.first { $0.id == id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Messages draws the app icon over this corner.
            Text(event.map { "\($0.profiles?.username ?? "unknown") logged a life event" } ?? " ")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                .padding(.leading, 28)

            Button(action: openDrawer) {
                Text(title)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true) // a Mac button would cut it to one line
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the full stock")

            HStack {
                Text(stock.map { "$\($0.ticker)" } ?? " ")
                Spacer()
                if let stock, let event { Text(effect(of: event, on: stock)).fontWeight(.semibold).monospacedDigit() }
            }
            .font(.subheadline).lineLimit(1)

            Group {
                switch event?.status {
                case .pending: if let event { VoteButtons(event: event, isBusy: isVoting, vote: vote) }
                case .applied: result("Confirmed", "checkmark", .accent)
                case .rejected: result("Rejected", "xmark", .red)
                case nil: Color.clear
                }
            }
            .frame(height: 38)

            HStack {
                Text(notice ?? (isOffline ? "Can't refresh. This may be old." : event?.tally ?? " "))
                    .foregroundStyle(notice == nil ? .secondary : .primary).lineLimit(2)
                Spacer(minLength: 4)
                Button("Details", action: openDrawer).buttonStyle(.borderless).fontWeight(.semibold).fixedSize()
            }
            .font(.footnote).frame(height: 36)
        }
        .padding(EdgeInsets(top: 11, leading: 14, bottom: 14, trailing: 14))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await keepFresh() }
    }

    private var title: String {
        if let stock, let event { return "\(stock.name): \(event.title)" }
        if stock != nil { return "This event no longer exists." }
        return isOffline ? "Couldn't load this event. Trying again." : "Loading event"
    }

    private func effect(of event: LifeEvent, on stock: Stock) -> String {
        guard event.status == .pending else { return "now \(priceText(stock.price)) pts" }
        let prices = "\(priceText(stock.price)) → \(priceText(stock.price(after: event))) pts"
        guard event.dividend > 0 else { return prices }
        return event.multiplier == 1 ? "pays \(event.dividend) a share" : "\(prices), pays \(event.dividend) a share"
    }

    private func result(_ title: String, _ symbol: String, _ color: Color) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(color.opacity(0.38), in: .rect(cornerRadius: 10))
    }

    private func vote(_ choice: Int) {
        guard session.account != nil else { return openDrawer() }
        isVoting = true
        Task {
            do { try await Backend.vote(choice, on: id) } catch { notice = error.localizedDescription }
            await reload()
            isVoting = false
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            notice = nil
        }
    }

    private func reload() async {
        // A failed reload keeps the last numbers; the next pass tries again.
        do {
            stock = try await Backend.stock(stockID)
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
