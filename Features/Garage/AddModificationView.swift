import SwiftUI
import Combine

struct AddModificationView: View {
    let onAdd: (ModificationType, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedType: ModificationType = .wheels
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        typePicker
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)

                        Divider().background(GAC.border)

                        notesField
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                    }
                }
            }
            .navigationTitle("Add Modification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(GAC.textMuted)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onAdd(selectedType, notes.isEmpty ? nil : notes)
                        dismiss()
                    }
                    .foregroundColor(GAC.orange)
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TYPE")
                .font(.caption.weight(.semibold))
                .foregroundColor(GAC.textFaint)
                .kerning(0.4)

            let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ModificationType.allCases, id: \.self) { type in
                    TypeChip(type: type, isSelected: selectedType == type)
                        .onTapGesture { selectedType = type }
                }
            }
        }
    }

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NOTES (OPTIONAL)")
                .font(.caption.weight(.semibold))
                .foregroundColor(GAC.textFaint)
                .kerning(0.4)

            TextField("e.g. Enkei RPF1, Remark cat-back", text: $notes)
                .foregroundColor(GAC.textMain)
                .padding(12)
                .background(GAC.raised)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
        }
    }
}

// MARK: - Type chip

private struct TypeChip: View {
    let type: ModificationType
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: type.symbolName)
                .font(.system(size: 11))
            Text(type.displayName)
                .font(.system(.caption, weight: .medium))
        }
        .foregroundColor(isSelected ? GAC.bg : GAC.textMuted)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(isSelected ? GAC.orange : GAC.raised)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.clear : GAC.border, lineWidth: 1)
        )
    }
}

#Preview {
    AddModificationView { _, _ in }
}
