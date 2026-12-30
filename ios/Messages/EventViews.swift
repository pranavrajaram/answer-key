import SwiftUI

/// Confirm and Dispute, side by side. The one this player already chose is filled in.
struct VoteButtons: View {
    let event: LifeEvent
    let isBusy: Bool
    let vote: (Int) -> Void
    private let session = Session.shared

    var body: some View {
        HStack(spacing: 8) {
            button("Confirm", "Confirmed", 1, .accent)
            button("Dispute", "Disputed", -1, .red)
        }
    }

    private func button(_ title: String, _ chosenTitle: String, _ choice: Int, _ color: Color) -> some View {
        let isMine = event.vote(of: session.userID) == choice
        return Button { vote(choice) } label: {
            Text(isMine ? chosenTitle : title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(color.opacity(isMine ? 0.38 : 0.14), in: .rect(cornerRadius: 10))
                .overlay { if isMine { RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 2) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isBusy || isMine)
        .accessibilityAddTraits(isMine ? .isSelected : [])
    }
}

/// One life event in the drawer, with voting while it is still undecided.
struct EventRow: View {
    let event: LifeEvent
    let stock: Stock
    let isBusy: Bool
    var showsStock = false
    let drawer: Drawer
    let vote: (Int) -> Void
    private let session = Session.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsStock ? "\(stock.name): \(event.title)" : event.title).font(.subheadline.weight(.medium))
                    Text("\(LifeEvent.effect(multiplier: event.multiplier, dividend: event.dividend)) · by \(event.profiles?.username ?? "unknown")")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(event.tally).font(.caption).foregroundStyle(.secondary)
                }
                if event.status == .pending {
                    Spacer()
                    Button("Send event to chat", systemImage: "arrow.up.circle.fill") { drawer.post(stock.card(for: event)) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).font(.title2)
                }
            }
            if event.status == .pending, session.account != nil { VoteButtons(event: event, isBusy: isBusy, vote: vote) }
        }
        .rowPaddingOnMac()
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}
