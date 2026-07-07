import SwiftUI

/// A tap-to-open searchable single-value picker, styled as a form row to
/// match `SpotComposerFields`' plain text-field rows. Used for make/color so
/// users can pick from a real option list — or correct a wrong AI guess —
/// instead of free-typing. Generic enough for any single-string selection,
/// not tied to cars.
struct SearchableSelectField: View {
    let label: String
    let placeholder: String
    @Binding var selection: String
    let options: [String]

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack {
                Text(label)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
                    .frame(width: 70, alignment: .leading)
                Text(selection.isEmpty ? placeholder : selection)
                    .foregroundColor(selection.isEmpty ? AppColor.textFaint : AppColor.textMain)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            SearchableSelectSheet(title: "Choose \(label.lowercased())", options: options, selection: $selection)
        }
    }
}

private struct SearchableSelectSheet: View {
    let title: String
    let options: [String]
    @Binding var selection: String

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// Prefix matches rank before substring matches (both alphabetical
    /// within their group) so searching "ho" surfaces Honda ahead of any
    /// option that merely contains "ho" elsewhere, and "h" surfaces every
    /// make starting with H (Honda, Hyundai, ...) first.
    private var filtered: [String] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return options }
        let prefixMatches = options.filter { $0.lowercased().hasPrefix(query) }.sorted()
        let containsMatches = options
            .filter { !$0.lowercased().hasPrefix(query) && $0.lowercased().contains(query) }
            .sorted()
        return prefixMatches + containsMatches
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                if options.isEmpty {
                    Text("No options loaded yet.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textFaint)
                } else {
                    List {
                        ForEach(filtered, id: \.self) { option in
                            Button {
                                selection = option
                                dismiss()
                            } label: {
                                HStack {
                                    Text(option)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(AppColor.textMain)
                                    Spacer()
                                    if option == selection {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(AppColor.brakeOrange)
                                    }
                                }
                            }
                            .listRowBackground(AppColor.raised)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .searchable(text: $query, prompt: "Search")
                }
            }
            .navigationTitle(title)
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
    SearchableSelectField(
        label: "Make", placeholder: "e.g. Subaru",
        selection: .constant(""),
        options: ["Honda", "Hyundai", "Ford", "Porsche"]
    )
    .background(AppColor.raised)
}
