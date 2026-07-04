import SwiftUI

/// Make + model only, per v1 — no trim/generation/year. Backed by
/// `CarDefinitionService.fetchDistinctMakeModels()`, already deduped
/// against multiple year-range/trim rows for the same model.
struct SpecificCarPickerView: View {
    let options: [(make: String, model: String)]
    let selectedMake: String?
    let selectedModel: String?
    let onSelect: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [(make: String, model: String)] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return options }
        let q = query.lowercased()
        return options.filter { $0.make.lowercased().contains(q) || $0.model.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                GC.bg.ignoresSafeArea()

                if options.isEmpty {
                    Text("No cars loaded yet.")
                        .font(.subheadline)
                        .foregroundColor(GC.textFaint)
                } else {
                    List {
                        ForEach(filtered, id: \.model) { option in
                            Button {
                                onSelect(option.make, option.model)
                                dismiss()
                            } label: {
                                HStack {
                                    Text("\(option.make) \(option.model)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(GC.textMain)
                                    Spacer()
                                    if option.make == selectedMake && option.model == selectedModel {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(GC.orange)
                                    }
                                }
                            }
                            .listRowBackground(GC.raised)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .searchable(text: $query, prompt: "Search make or model")
                }
            }
            .navigationTitle("Choose a car")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    SpecificCarPickerView(
        options: [("Honda", "Civic"), ("Ford", "F-150"), ("Porsche", "911")],
        selectedMake: nil, selectedModel: nil, onSelect: { _, _ in }
    )
}
