import Observation
import SwiftUI

/// What the drawer is showing, and what it can ask Messages to do.
@MainActor @Observable final class Drawer {
    enum Page: Hashable { case market(UUID), newMarket, signIn }

    var path: [Page] = []
    var isExpanded = false
    var failure: String?
    @ObservationIgnored var expand: () -> Void = {}
    @ObservationIgnored var post: (Market) -> Void = { _ in }

    func open(_ link: MarketLink?) {
        if let link { path = [.market(link.id)] }
    }

    /// Pages with a keyboard need the full-height drawer.
    func show(_ page: Page) {
        path.append(page)
        expand()
    }
}

struct DrawerView: View {
    @Bindable var drawer: Drawer

    var body: some View {
        NavigationStack(path: $drawer.path) {
            MarketList(drawer: drawer)
                .navigationDestination(for: Drawer.Page.self) { page in
                    switch page {
                    case .market(let id): MarketDetail(id: id, drawer: drawer)
                    case .newMarket: NewMarket(drawer: drawer)
                    case .signIn: SignIn(drawer: drawer)
                    }
                }
        }
        .alert("That didn't work", isPresented: Binding(get: { drawer.failure != nil }, set: { if !$0 { drawer.failure = nil } })) {
            Button("OK") {}
        } message: { Text(drawer.failure ?? "") }
        .task {
            // Back from reading the email: carry on at the code.
            if drawer.path.isEmpty, SentCode.email != nil { drawer.show(.signIn) }
        }
    }
}

struct MarketList: View {
    let drawer: Drawer
    @State private var markets: [Market]?
    @State private var failure: String?
    private let session = Session.shared

    var body: some View {
        List {
            if let failure {
                ContentUnavailableView("Couldn't load markets", systemImage: "wifi.slash", description: Text(failure))
            } else if let markets {
                section("Open", markets.filter { $0.status == .open })
                section("Needs a result", markets.filter { $0.status == .awaitingResult })
                if markets.isEmpty { ContentUnavailableView("No open markets", systemImage: "questionmark.bubble") }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(session.account.map { "\($0.balance) pts" } ?? "Markets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if let account = session.account {
                    Menu(account.username) {
                        Button("Sign out", role: .destructive) { Task { try? await Backend.signOut() } }
                    }
                } else {
                    Button("Sign in") { drawer.show(.signIn) }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New market", systemImage: "plus") { drawer.show(session.account == nil ? .signIn : .newMarket) }
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    @ViewBuilder private func section(_ title: String, _ markets: [Market]) -> some View {
        if !markets.isEmpty {
            Section(title) {
                ForEach(markets) { market in
                    HStack {
                        Button { drawer.path.append(.market(market.id)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(market.question).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text(leader(of: market)).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button("Send to chat", systemImage: "arrow.up.circle.fill") { drawer.post(market) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .font(.title2)
                    }
                }
            }
        }
    }

    private func leader(of market: Market) -> String {
        let top = zip(market.options, market.odds()).max { $0.1 < $1.1 }
        return "\(top.map { "\($0.0) \(percent($0.1))" } ?? "") · \(market.pot) pts"
    }

    private func load() async {
        do {
            markets = try await Backend.unresolvedMarkets()
            failure = nil
        } catch {
            if markets == nil, !Task.isCancelled { failure = error.localizedDescription }
        }
        await session.refresh()
    }
}
