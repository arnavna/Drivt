import SwiftUI

/// Shared "section title (+ optional page count) + Add button" header used
/// by Your Cars and Dream Cars.
struct GarageSectionHeader: View {
    let title: String
    var pageLabel: String?
    let addLabel: String
    let onAdd: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.subheadline.bold())
                .foregroundColor(GAC.textMain)

            if let pageLabel {
                Text(pageLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(GAC.textFaint)
            }

            Spacer()

            Button(action: onAdd) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                    Text(addLabel)
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(GAC.orange)
            }
        }
        .padding(.horizontal, 16)
    }
}

#Preview {
    GarageSectionHeader(title: "Your cars", pageLabel: "1/2", addLabel: "Add car", onAdd: {})
        .padding(.vertical, 12)
        .background(GAC.bg)
}
