import SwiftUI

extension Color {
    /// The website's teal, brighter on dark backgrounds.
    static let accent = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.08, green: 0.66, blue: 0.60, alpha: 1)
            : UIColor(red: 0.06, green: 0.46, blue: 0.43, alpha: 1)
    })
}

/// One outcome, with its odds as a filled bar.
struct OddsRow: View {
    let option: String
    let odds: Double
    var held = 0
    var isSelected = false
    var isWinner = false

    var body: some View {
        HStack(spacing: 8) {
            if isWinner { Image(systemName: "checkmark.circle.fill") }
            Text(option).fontWeight(.medium).lineLimit(1)
            if held > 0 {
                Text("you: \(held)").font(.caption).foregroundStyle(.secondary).layoutPriority(1)
            }
            Spacer(minLength: 4)
            Text(percent(odds)).fontWeight(.semibold).monospacedDigit().contentTransition(.numericText())
                .layoutPriority(2)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .background(alignment: .leading) {
            GeometryReader { box in
                Color.accent.opacity(isSelected || isWinner ? 0.38 : 0.18).frame(width: box.size.width * odds)
            }
        }
        .background(Color.primary.opacity(0.05))
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            if isSelected { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accent, lineWidth: 2) }
        }
        .animation(.snappy, value: odds)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(option), \(percent(odds))\(held > 0 ? ", you hold \(held)" : "")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
