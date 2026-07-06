//
//  ActivityFeedRow.swift
//  Apex
//
//  One friend-activity row in the Home feed.
//

import SwiftUI

struct ActivityFeedRow: View {
    let item: ActivityItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let carRef = item.carRef {
                NavigationLink(value: carRef) {
                    carPhoto(carRef)
                }
                .buttonStyle(.plain)
            } else {
                avatar
            }

            VStack(alignment: .leading, spacing: 3) {
                (
                    Text(item.person).font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColor.textMain)
                    + Text(" \(item.action)").font(.subheadline)
                        .foregroundColor(AppColor.textMuted)
                )
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Circle()
                        .fill(kindColor)
                        .frame(width: 5, height: 5)
                    Text(item.place)
                        .foregroundStyle(AppColor.textMuted)
                    Text("·")
                        .foregroundStyle(AppColor.textFaint)
                    Text(item.timeAgo)
                        .foregroundStyle(AppColor.textFaint)
                }
                .font(.caption.weight(.medium))
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    private var avatar: some View {
        Circle()
            .fill(AppColor.raised)
            .frame(width: 36, height: 36)
            .overlay(
                Text(initials)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColor.textMain)
            )
    }

    private var initials: String {
        String(item.person.prefix(1))
    }

    private func carPhoto(_ carRef: ActivityCarRef) -> some View {
        ZStack {
            AppColor.raised
            if let urlString = carRef.imageURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Car2DSilhouette(type: .infer(make: carRef.make, model: carRef.model), tint: AppColor.textFaint)
                        .padding(6)
                }
            } else {
                Car2DSilhouette(type: .infer(make: carRef.make, model: carRef.model), tint: AppColor.textFaint)
                    .padding(6)
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
    }

    /// Accent color reflects the kind of activity (Night Drive color rules).
    private var kindColor: Color {
        switch item.kind {
        case .spot:   return AppColor.teal
        case .drive:  return AppColor.brakeOrange
        case .garage: return AppColor.garageBlue
        case .social: return AppColor.successGreen
        case .game:   return AppColor.amber
        }
    }
}

#Preview {
    VStack(spacing: 0) {
        ForEach(HomeSampleData.activity) { ActivityFeedRow(item: $0) }
    }
    .padding()
    .background(AppColor.background)
}
