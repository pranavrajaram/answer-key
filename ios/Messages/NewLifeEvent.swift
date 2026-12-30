import SwiftUI

/// Logs something that happened to a friend, then offers the card for the others to vote on.
/// Logging counts as the first confirmation.
struct NewLifeEvent: View {
    let stock: UUID
    let drawer: Drawer

    @State private var preset: LifeEventPreset? = LifeEventPreset.all[0]
    @State private var note = ""
    @State private var goesUp = true
    @State private var percent: Int? = 10
    @State private var dividend: Int? = 0
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                Picker("What happened?", selection: $preset) {
                    ForEach(LifeEventPreset.all) { Text("\($0.emoji) \($0.label)").tag(Optional($0)) }
                    Text("✏️ Something else").tag(LifeEventPreset?.none)
                }
                TextField(preset == nil ? "Describe it" : "Add a note (optional)", text: $note)
                    .onChange(of: note) { note = String(note.prefix(120)) }
            } footer: {
                if preset != nil { Text(LifeEvent.effect(multiplier: multiplier, dividend: payout)) }
            }
            if preset == nil {
                Section {
                    Picker("Price goes", selection: $goesUp) {
                        Text("Up").tag(true)
                        Text("Down").tag(false)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Percent") {
                        TextField("Percent", value: $percent, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Points paid per share") {
                        TextField("Points paid per share", value: $dividend, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text(isInRange ? "\(LifeEvent.effect(multiplier: multiplier, dividend: payout)). Payouts come from the fees this stock has collected."
                         : "The price can go up by at most 400% or down by at most 99%.")
                }
            }
        }
        .navigationTitle("Life event")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(isSaving ? "Logging…" : "Log", action: save).fontWeight(.semibold).disabled(!isValid || isSaving)
        }
    }

    private var cleanNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    // The database accepts multipliers above 0 and up to 5.
    private var isInRange: Bool { (0...(goesUp ? 400 : 99)).contains(percent ?? 0) && (0...1000).contains(dividend ?? 0) }
    private var isValid: Bool { preset != nil || (!cleanNote.isEmpty && isInRange) }

    private var multiplier: Double {
        if let preset { return preset.multiplier }
        return isInRange ? 1 + Double((goesUp ? 1 : -1) * (percent ?? 0)) / 100 : 1
    }

    private var payout: Int { preset?.dividend ?? (isInRange ? dividend ?? 0 : 0) }

    private func save() {
        let label = preset.map { cleanNote.isEmpty ? $0.label : "\($0.label) — \(cleanNote)" } ?? cleanNote
        isSaving = true
        Task {
            do {
                let id = try await Backend.logEvent(type: preset?.id ?? "custom", label: label, multiplier: multiplier, dividend: payout, on: stock)
                // Leave first: if the card fails, logging again would make a second event.
                drawer.path.removeLast()
                let latest = try await Backend.stock(stock)
                if let event = latest.events.first(where: { $0.id == id }) { drawer.post(latest.card(for: event)) }
            } catch {
                drawer.failure = error.localizedDescription
            }
            isSaving = false
        }
    }
}
