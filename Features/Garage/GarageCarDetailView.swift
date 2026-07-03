import SwiftUI

/// Detail sheet for an owned or dream car (editable) — as opposed to
/// `CarDetailView`, which is the read-only spotted-car version.
struct GarageCarDetailView: View {
    let car: GarageCar
    let isDailyDriver: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// `nil` for dream cars — daily driver only applies to owned cars.
    let onToggleDailyDriver: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header

                        sectionBlock(title: "Photo") {
                            photoBlock
                        }

                        if let notes = car.notes, !notes.isEmpty {
                            sectionBlock(title: "Notes") {
                                Text(notes)
                                    .font(.subheadline)
                                    .foregroundColor(GAC.textMuted)
                            }
                        }

                        sectionBlock(title: "Details") {
                            VStack(spacing: 0) {
                                infoRow("Make", car.make)
                                Divider().background(GAC.border)
                                infoRow("Model", car.model)
                                if let year = car.year {
                                    Divider().background(GAC.border)
                                    infoRow("Year", "\(year)")
                                }
                                if let color = car.color {
                                    Divider().background(GAC.border)
                                    infoRow("Color", color)
                                }
                            }
                            .background(GAC.raised)
                            .cornerRadius(10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
                        }

                        sectionBlock(title: "") {
                            CarInfoFactsView(make: car.make, model: car.model)
                        }

                        actions

                        Spacer(minLength: 40)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(
            "Delete \(car.displayTitle)?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                onDelete()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(car.displayTitle)
                    .font(.title2.bold())
                    .foregroundColor(GAC.textMain)
                if isDailyDriver {
                    Text("Daily driver")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(GAC.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(GAC.orange.opacity(0.12))
                        .cornerRadius(4)
                }
            }
            if let nickname = car.nickname {
                Text(nickname)
                    .font(.subheadline)
                    .foregroundColor(GAC.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    private var photoBlock: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(GAC.surface)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

            if let urlString = car.imageURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ProgressView().tint(GAC.textFaint)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Car2DSilhouette(
                    type: .infer(make: car.make, model: car.model),
                    tint: car.carType == .dream ? GAC.amber : GAC.blue
                )
                .frame(width: 200, height: 90)
            }
        }
        .frame(height: 190)
        .clipped()
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if let onToggleDailyDriver {
                Button(action: onToggleDailyDriver) {
                    Text(isDailyDriver ? "Remove as daily driver" : "Set as daily driver")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(GAC.textMain)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(GAC.raised)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
                }
            }

            Button(action: onEdit) {
                Text("Edit")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GAC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(GAC.orange)
                    .cornerRadius(10)
            }

            Button {
                showDeleteConfirmation = true
            } label: {
                Text("Delete")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(GAC.raised)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.4), lineWidth: 1))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GAC.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundColor(GAC.textFaint)
            Spacer()
            Text(value).font(.subheadline.weight(.medium)).foregroundColor(GAC.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

#Preview {
    GarageCarDetailView(
        car: GarageCar(
            id: UUID(), ownerID: UUID(), carType: .owned,
            make: "Mazda", model: "MX-5", year: 2019, color: "Soul Red",
            nickname: "The Weekend Car", notes: "Track days only.",
            imageURL: nil, createdAt: .now
        ),
        isDailyDriver: true,
        onEdit: {}, onDelete: {}, onToggleDailyDriver: {}
    )
}
