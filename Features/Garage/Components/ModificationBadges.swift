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
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(GAC.textFaint)
                    .padding(.horizontal, 4)
                    .frame(height: 18)
                    .background(GAC.surface.opacity(0.88))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(GAC.border, lineWidth: 0.5))
                    .cornerRadius(4)
            }
        }
    }
}

struct ModificationBadge: View {
    let type: ModificationType

    var body: some View {
        Image(systemName: type.symbolName)
            .font(.system(size: 8, weight: .semibold))
            .foregroundColor(GAC.textMuted)
            .frame(width: 18, height: 18)
            .background(GAC.surface.opacity(0.88))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(GAC.border, lineWidth: 0.5))
            .cornerRadius(4)
    }
}
