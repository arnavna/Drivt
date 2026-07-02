import SwiftUI

/// Shows the static, local car-facts lookup (see CarInfoService). Renders
/// a clean empty state instead of hiding when nothing matches, per the
/// "More info coming soon" MVP requirement.
struct CarInfoFactsView: View {
    let make: String
    let model: String

    private var facts: CarInfoFacts? {
        let facts = CarInfoService.facts(make: make, model: model)
        return (facts?.hasAnyFact == true) ? facts : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Car info")
                .font(.caption.weight(.semibold))
                .foregroundColor(GAC.textFaint)
                .textCase(.uppercase)
                .kerning(0.4)

            if let facts {
                VStack(spacing: 0) {
                    row("First released", facts.firstReleased)
                    row("Top speed", facts.topSpeed)
                    row("Body style", facts.bodyStyle)
                    row("Engine", facts.engineSummary)
                    row("Typical mileage", facts.typicalMileage)
                    row("Units sold", facts.unitsSold)
                    row("Worth knowing", facts.profitabilityNote)

                    if let funFacts = facts.funFacts {
                        Divider().background(GAC.border)
                        Text(funFacts)
                            .font(.caption)
                            .foregroundColor(GAC.textMuted)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                    }
                }
                .background(GAC.raised)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
            } else {
                HStack {
                    Text("More info coming soon")
                        .font(.caption)
                        .foregroundColor(GAC.textFaint)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(GAC.raised)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?) -> some View {
        if let value {
            VStack(spacing: 0) {
                HStack {
                    Text(label)
                        .font(.subheadline)
                        .foregroundColor(GAC.textFaint)
                    Spacer()
                    Text(value)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(GAC.textMuted)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                Divider().background(GAC.border)
            }
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        CarInfoFactsView(make: "Subaru", model: "WRX")
        CarInfoFactsView(make: "Yugo", model: "GV")
    }
    .padding(16)
    .background(GAC.bg)
}
