import SwiftUI

struct CarDetailView: View {
    let car: SpottedCarEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {

                    // Nav bar
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("Garage")
                                    .font(.subheadline.weight(.medium))
                            }
                            .foregroundColor(GAC.textMuted)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 16)

                    // Car name header
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(car.make) \(car.model)")
                            .font(.title2.bold())
                            .foregroundColor(GAC.textMain)
                        Text(car.location)
                            .font(.subheadline)
                            .foregroundColor(GAC.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)

                    // 3D model placeholder
                    sectionBlock(title: "3D Model") {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(GAC.surface)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

                            VStack(spacing: 16) {
                                Car2DSilhouette(type: car.silhouette, tint: GAC.blue)
                                    .frame(width: 200, height: 90)

                                Text("3D model coming soon")
                                    .font(.caption)
                                    .foregroundColor(GAC.textFaint)
                            }
                            .padding(24)
                        }
                        .frame(height: 190)
                    }

                    // Photo placeholder
                    sectionBlock(title: "Your Photo") {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(GAC.surface)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

                            VStack(spacing: 8) {
                                Image(systemName: "camera")
                                    .font(.system(size: 28))
                                    .foregroundColor(GAC.textFaint)
                                Text("Photo from your spot")
                                    .font(.caption)
                                    .foregroundColor(GAC.textFaint)
                            }
                        }
                        .frame(height: 160)
                    }

                    // Car info
                    sectionBlock(title: "Info") {
                        VStack(spacing: 0) {
                            infoRow(label: "Make", value: car.make)
                            Divider().background(GAC.border)
                            infoRow(label: "Model", value: car.model)
                            Divider().background(GAC.border)
                            infoRow(label: "Spotted", value: car.location)
                            Divider().background(GAC.border)
                            infoRow(label: "Rarity", value: car.rarity.label, valueColor: car.rarity.color)
                        }
                        .background(GAC.raised)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
                    }

                    Spacer(minLength: 40)
                }
            }
        }
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(GAC.textFaint)
                .textCase(.uppercase)
                .kerning(0.4)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    private func infoRow(label: String, value: String, valueColor: Color = GAC.textMuted) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(GAC.textFaint)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundColor(valueColor)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

#Preview {
    CarDetailView(car: GarageMockData.spottedCars[0])
}
