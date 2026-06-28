import SwiftUI

struct ExpandableModsSection: View {
    let car: GarageCar

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Toggle row
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    Text(car.mods.isEmpty ? "Mods & info" : "Mods & info · \(car.mods.count)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GAC.textMuted)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundColor(GAC.textFaint)
                }
                .padding(.vertical, 10)
            }

            if expanded {
                Divider().background(GAC.border)

                // Specs
                VStack(alignment: .leading, spacing: 6) {
                    specRow(label: "Engine",       value: car.specs.engine)
                    specRow(label: "Transmission", value: car.specs.transmission)
                    specRow(label: "Color",        value: car.specs.color)
                }
                .padding(.top, 10)

                if !car.mods.isEmpty {
                    Divider().background(GAC.border).padding(.vertical, 8)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(car.mods) { mod in
                            HStack {
                                Text(mod.name)
                                    .font(.caption)
                                    .foregroundColor(GAC.textMuted)
                                Spacer()
                                Text(mod.category)
                                    .font(.caption2.weight(.medium))
                                    .foregroundColor(GAC.textFaint)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)
            }
        }
    }

    private func specRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundColor(GAC.textFaint)
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundColor(GAC.textMuted)
        }
    }
}

#Preview {
    ExpandableModsSection(car: GarageMockData.myCars[0])
        .padding(16)
        .background(GAC.raised)
}
