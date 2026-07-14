import SwiftUI
import Combine

/// A horizontal row of small modification-type icons. Shows up to `maxVisible`
/// badges, then a "+N" pill for any overflow.
struct ModificationBadgeRow: View {
    let modifications: [CarModification]
    var maxVisible: Int = 4

    var body: some View {
        HStack(spacing: 3) {
            ForEach(modifications.prefix(maxVisible)) { mod in
                ModificationBadge(type: mod.type)
            }

            let overflow = modifications.count - maxVisible
            if overflow > 0 {
                Text("+\(overflow)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(GAC.textFaint)
                    .padding(.horizontal, 8)
                    .frame(height: 36)
                    .background(GAC.surface.opacity(0.88))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
                    .cornerRadius(8)
            }
        }
    }
}

struct ModificationBadge: View {
    let type: ModificationType

    var body: some View {
        Image(systemName: type.symbolName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(GAC.textMuted)
            .frame(width: 36, height: 36)
            .background(GAC.surface.opacity(0.88))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
            .cornerRadius(8)
    }
}
