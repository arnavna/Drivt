//
//  ActivityCarDetailView.swift
//  Apex
//
//  Read-only detail screen for a car referenced from the Home activity
//  feed. Used for both the user's own and friends' garage/dream-car
//  activities, so it never exposes edit/delete (see GarageCarDetailView
//  for the owner-only editable version).
//

import SwiftUI
import NukeUI
import Nuke

struct ActivityCarDetailView: View {
    let carRef: ActivityCarRef

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(carRef.displayTitle)
                            .font(.title2.bold())
                            .foregroundColor(AppColor.textMain)
                        Text(carRef.carType == .dream ? "Dream car" : "In the garage")
                            .font(.subheadline)
                            .foregroundColor(AppColor.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)

                    sectionBlock(title: "Photo") {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(AppColor.surface)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))

                            if let urlString = carRef.imageURL, let url = URL(string: urlString) {
                                LazyImage(url: url) { state in
                                    if let image = state.image {
                                        image.resizable().scaledToFill()
                                    } else {
                                        ProgressView().tint(AppColor.textFaint)
                                    }
                                }
                                .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 220))])
                                .animation(.easeInOut(duration: 0.25))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            } else {
                                Car2DSilhouette(type: .infer(make: carRef.make, model: carRef.model), tint: AppColor.garageBlue)
                                    .frame(width: 200, height: 90)
                                    .padding(24)
                            }
                        }
                        .frame(height: 220)
                        .clipped()
                    }

                    sectionBlock(title: "Details") {
                        VStack(spacing: 0) {
                            infoRow(label: "Make", value: carRef.make)
                            Divider().overlay(AppColor.border)
                            infoRow(label: "Model", value: carRef.model)
                            if let year = carRef.year {
                                Divider().overlay(AppColor.border)
                                infoRow(label: "Year", value: "\(year)")
                            }
                            if let color = carRef.color, !color.isEmpty {
                                Divider().overlay(AppColor.border)
                                infoRow(label: "Color", value: color)
                            }
                            if let nickname = carRef.nickname, !nickname.isEmpty {
                                Divider().overlay(AppColor.border)
                                infoRow(label: "Nickname", value: nickname)
                            }
                        }
                        .background(AppColor.raised)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 12)
            }
        }
        .navigationTitle(carRef.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.textFaint)
                .textCase(.uppercase)
                .kerning(0.4)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundColor(AppColor.textFaint)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

#Preview {
    NavigationStack {
        ActivityCarDetailView(carRef: ActivityCarRef(
            id: UUID(), make: "Subaru", model: "WRX", year: 2020,
            color: "Blue", nickname: "The Rex", imageURL: nil, carType: .owned
        ))
    }
    .preferredColorScheme(.dark)
}
