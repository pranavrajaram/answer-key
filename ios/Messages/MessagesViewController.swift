import Messages
import SwiftUI

/// Messages makes one of these for the drawer and one for every market card on screen.
final class MessagesViewController: MSMessagesAppViewController {
    private let drawer = Drawer()
    private var host: UIHostingController<AnyView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        #if targetEnvironment(simulator)
        // The iOS 26.3 simulator never tells a live bubble which message it is showing.
        if presentationStyle == .transcript { showBubble(MarketLink(Self.lastSent)) }
        #endif
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        if presentationStyle == .transcript {
            showBubble(MarketLink(conversation.selectedMessage?.url))
        } else {
            showDrawer(selecting: conversation.selectedMessage)
        }
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        drawer.open(MarketLink(message.url))
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        drawer.isExpanded = presentationStyle == .expanded
    }

    override func contentSizeThatFits(_ size: CGSize) -> CGSize {
        guard let host else { return size }
        return CGSize(width: size.width, height: host.sizeThatFits(in: size).height)
    }

    private func showBubble(_ link: MarketLink?) {
        if let link {
            show(MarketBubble(link: link) { [weak self] in self?.requestPresentationStyle(.expanded) })
        } else {
            show(Text("This market can't be shown.").foregroundStyle(.secondary).padding())
        }
    }

    private func showDrawer(selecting message: MSMessage?) {
        drawer.isExpanded = presentationStyle == .expanded
        drawer.expand = { [weak self] in self?.requestPresentationStyle(.expanded) }
        drawer.post = { [weak self] in self?.post($0) }
        if host == nil { show(DrawerView(drawer: drawer)) }
        if let message { drawer.open(MarketLink(message.url)) }
    }

    private func post(_ market: Market) {
        guard let conversation = activeConversation else { return }
        let selected = conversation.selectedMessage
        let isSameMarket = MarketLink(selected?.url)?.id == market.id
        let message = MSMessage(market: market, session: isSameMarket ? selected?.session : nil)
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
