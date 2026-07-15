import SwiftUI
import Combine

/// A horizontal row of small modification-type icons. Shows up to `maxVisible`
/// badges, then a "+N" pill for any overflow.
///
/// Pass `compact: true` when embedding inline in a text row — icons shrink to
/// text-line height (16 pt) so they sit flush with subtitle copy.
struct ModificationBadgeRow: View {
    let modifications: [CarModification]
    var maxVisible: Int = 4
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 2 : 3) {
            ForEach(modifications.prefix(maxVisible)) { mod in
                ModificationBadge(type: mod.type, compact: compact)
            }

            let overflow = modifications.count - maxVisible
            if overflow > 0 {
                Text("+\(overflow)")
                    .font(.system(size: compact ? 9 : 12, weight: .semibold))
                    .foregroundColor(GAC.textFaint)
                    .padding(.horizontal, compact ? 5 : 8)
                    .frame(height: compact ? 16 : 36)
                    .background(GAC.surface.opacity(0.88))
                    .overlay(RoundedRectangle(cornerRadius: compact ? 4 : 8).stroke(GAC.border, lineWidth: 1))
                    .cornerRadius(compact ? 4 : 8)
            }
        }
    }
}

struct ModificationBadge: View {
    let type: ModificationType
    var compact: Bool = false

    var body: some View {
        Image(systemName: type.symbolName)
            .font(.system(size: compact ? 9 : 16, weight: .semibold))
            .foregroundColor(GAC.textMuted)
            .frame(width: compact ? 16 : 36, height: compact ? 16 : 36)
            .background(GAC.surface.opacity(0.88))
            .overlay(RoundedRectangle(cornerRadius: compact ? 4 : 8).stroke(GAC.border, lineWidth: 1))
            .cornerRadius(compact ? 4 : 8)
    }
}
