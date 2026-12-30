import Observation
import SwiftUI

/// What the drawer is showing, and what it can ask Messages to do.
@MainActor @Observable final class Drawer {
    enum Page: Hashable { case market(UUID), newMarket, stock(UUID), newEvent(UUID), signIn }
    enum Tab { case markets, stocks }

    var path: [Page] = []
    var tab = Tab.markets
    var isExpanded = false
    var failure: String?
    @ObservationIgnored var expand: () -> Void = {}
    @ObservationIgnored var post: (Card) -> Void = { _ in }

    func open(_ link: CardLink?) {
        switch link {
        case .market(let id, _): (tab, path) = (.markets, [.market(id)])
        case .stock(let id), .event(_, let id): (tab, path) = (.stocks, [.stock(id)])
        case nil: break
        }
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
            Home(drawer: drawer)
                .navigationDestination(for: Drawer.Page.self) { page in
                    switch page {
                    case .market(let id): MarketDetail(id: id, drawer: drawer)
                    case .newMarket: NewMarket(drawer: drawer)
                    case .stock(let id): StockDetail(id: id, drawer: drawer)
                    case .newEvent(let id): NewLifeEvent(stock: id, drawer: drawer)
                    case .signIn: SignIn(drawer: drawer)
                    }
                }
        }
        .fittedToMac()
        .alert("That didn't work", isPresented: Binding(get: { drawer.failure != nil }, set: { if !$0 { drawer.failure = nil } })) {
            Button("OK") {}
        } message: { Text(drawer.failure ?? "") }
        .task {
            // Back from reading the email: carry on at the code.
            if drawer.path.isEmpty, SentCode.email != nil { drawer.show(.signIn) }
        }
    }
}

extension View {
    /// List rows have no room above and below them on a Mac.
    @ViewBuilder func rowPaddingOnMac() -> some View {
        #if targetEnvironment(macCatalyst)
        padding(.vertical, 5)
        #else
        self
        #endif
    }

    /// Messages on a Mac always gives the drawer 320 by 480 points, so phone spacing would waste most of it.
    @ViewBuilder func fittedToMac() -> some View {
        #if targetEnvironment(macCatalyst)
        environment(\.defaultMinListRowHeight, 40)
            .listSectionSpacing(8)
            .contentMargins(.horizontal, 10, for: .scrollContent)
            .contentMargins(.top, 6, for: .scrollContent)
        #else
        self
        #endif
    }
}

/// The two lists, with the account on top.
private struct Home: View {
    @Bindable var drawer: Drawer
    private let session = Session.shared

    var body: some View {
        Group {
            switch drawer.tab {
            case .markets: MarketList(drawer: drawer)
            case .stocks: StockList(drawer: drawer)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Show", selection: $drawer.tab) {
                Text("Markets").tag(Drawer.Tab.markets)
                Text("Stocks").tag(Drawer.Tab.stocks)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.vertical, 6)
        }
        .navigationTitle(session.account.map { "\($0.balance) pts" } ?? "Answer Key")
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
            if drawer.tab == .markets {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New market", systemImage: "plus") { drawer.show(session.account == nil ? .signIn : .newMarket) }
                }
            }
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
                        Button("Send to chat", systemImage: "arrow.up.circle.fill") { drawer.post(market.card) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .font(.title2)
                    }
                    .rowPaddingOnMac()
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
