import Messages
import SwiftUI

/// Messages makes one of these for the drawer and one for every card on screen.
final class MessagesViewController: MSMessagesAppViewController {
    private let drawer = Drawer()
    private var host: UIHostingController<AnyView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        #if targetEnvironment(macCatalyst)
        // A Mac moves the bar into the window's toolbar, and a view inside Messages has none.
        UINavigationBar.appearance().preferredBehavioralStyle = .pad
        #endif
        #if targetEnvironment(simulator)
        // The iOS 26.3 simulator never tells a live bubble which message it is showing.
        if presentationStyle == .transcript { showBubble(CardLink(Self.lastSent)) }
        #endif
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        if presentationStyle == .transcript {
            showBubble(CardLink(conversation.selectedMessage?.url))
        } else {
            showDrawer(selecting: conversation.selectedMessage)
        }
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        drawer.open(CardLink(message.url))
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        drawer.isExpanded = presentationStyle == .expanded
    }

    override func contentSizeThatFits(_ size: CGSize) -> CGSize {
        guard let host else { return size }
        #if targetEnvironment(macCatalyst)
        let width = min(size.width, 320) // a Mac offers most of the window
        #else
        let width = size.width
        #endif
        return CGSize(width: width, height: host.sizeThatFits(in: CGSize(width: width, height: size.height)).height)
    }

    private func showBubble(_ link: CardLink?) {
        let openDrawer: () -> Void = { [weak self] in self?.requestPresentationStyle(.expanded) }
        switch link {
        case .market(let id, let options): show(MarketBubble(id: id, optionCount: options, openDrawer: openDrawer))
        case .stock(let id): show(StockBubble(id: id, openDrawer: openDrawer))
        case .event(let id, let stock): show(EventBubble(id: id, stockID: stock, openDrawer: openDrawer))
        case nil: show(Text("This card can't be shown.").foregroundStyle(.secondary).padding())
        }
    }

    private func showDrawer(selecting message: MSMessage?) {
        drawer.isExpanded = presentationStyle == .expanded
        drawer.expand = { [weak self] in self?.requestPresentationStyle(.expanded) }
        drawer.post = { [weak self] in self?.post($0) }
        if host == nil { show(DrawerView(drawer: drawer)) }
        if let message { drawer.open(CardLink(message.url)) }
    }

    private func post(_ card: Card) {
        guard let conversation = activeConversation else { return }
        let selected = conversation.selectedMessage
        let isSameCard = CardLink(selected?.url) == card.link
        let message = MSMessage(card: card, session: isSameCard ? selected?.session : nil)
        #if targetEnvironment(simulator)
        Self.lastSent = message.url
        #endif
        conversation.send(message) { [weak self] error in
            let failure = error?.localizedDescription
            Task { @MainActor in
                if let failure { self?.drawer.failure = failure } else { self?.dismiss() }
            }
        }
    }

    private func show(_ view: some View) {
        host?.willMove(toParent: nil)
        host?.view.removeFromSuperview()
        host?.removeFromParent()

        let next = UIHostingController(rootView: AnyView(view.tint(.accent)))
        next.view.backgroundColor = .clear
        addChild(next)
        next.view.frame = self.view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(next.view)
        next.didMove(toParent: self)
        host = next
    }

    #if targetEnvironment(simulator)
    private static var lastSent: URL?
    #endif
}
