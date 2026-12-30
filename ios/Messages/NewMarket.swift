import SwiftUI

private struct Outcome: Identifiable {
    let id = UUID()
    var label: String
    var percent: String
}

struct NewMarket: View {
    let drawer: Drawer

    @State private var question = ""
    @State private var options = [Outcome(label: "Yes", percent: "50"), Outcome(label: "No", percent: "50")]
    @State private var closesAt = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now.addingTimeInterval(86_400))!
    @State private var isCreating = false

    var body: some View {
        Form {
            Section("Question") {
                TextField("Will it rain on Saturday?", text: $question, axis: .vertical)
            }
            Section {
                ForEach($options) { $option in
                    HStack {
                        TextField("Outcome", text: $option.label)
                        TextField("Odds", text: $option.percent)
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing).monospacedDigit().frame(width: 44)
                            .accessibilityLabel("Starting odds for \(option.label)")
                        Text("%").foregroundStyle(.secondary)
                        if options.count > 2 {
                            Button("Remove outcome", systemImage: "minus.circle.fill") { options.removeAll { $0.id == option.id }; equalize() }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).tint(.red)
                        }
                    }
                }
                if options.count < 6 { Button("Add outcome", systemImage: "plus") { options.append(Outcome(label: "", percent: "")); equalize() } }
            } header: {
                HStack {
                    Text("Outcomes and starting odds")
                    Spacer()
                    Button("Reset", action: equalize).font(.footnote)
                }
            } footer: {
                Text(total == 100 ? "Total 100%" : "Total \(total)%. It must be exactly 100%.")
                    .foregroundStyle(total == 100 ? AnyShapeStyle(.primary) : AnyShapeStyle(.red))
            }
            Section {
                DatePicker("Closes", selection: $closesAt, in: Date.now...)
            }
        }
        .navigationTitle("New market")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(isCreating ? "Creating…" : "Create", action: create).fontWeight(.semibold).disabled(!isValid || isCreating)
        }
    }

    private var cleanQuestion: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanOptions: [String] { options.map { $0.label.trimmingCharacters(in: .whitespacesAndNewlines) } }

    private var percents: [Int] { options.map { Market.typedPercent($0.percent) } }
    private var total: Int { percents.reduce(0, +) }

    private func equalize() {
        for (index, percent) in Market.equalPercents(options.count).enumerated() { options[index].percent = "\(percent)" }
    }

    private var isValid: Bool {
        !cleanQuestion.isEmpty && !cleanOptions.contains("") && Set(cleanOptions).count == options.count
            && total == 100 && percents.allSatisfy { $0 > 0 } && closesAt > .now
    }

    private func create() {
        isCreating = true
        Task {
            do {
                let market = try await Backend.createMarket(question: cleanQuestion, options: cleanOptions, percents: percents, closesAt: closesAt)
                drawer.path = [.market(market.id)]
                drawer.post(market.card)
            } catch {
                drawer.failure = error.localizedDescription
            }
            isCreating = false
        }
    }
}
