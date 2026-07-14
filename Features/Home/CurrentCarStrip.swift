//
//  CurrentCarStrip.swift
//  Apex
//
//  Compact daily-driver strip for the top of Home.
//

import SwiftUI

struct CurrentCarStrip: View {
    let car: GarageCar

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(AppColor.raised)
                .frame(width: 56, height: 44)
                .overlay(
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(AppColor.textMuted)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Daily driver")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppColor.textFaint)
                Text(car.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textMain)
            }

            Spacer(minLength: 8)

            if let color = car.color, !color.isEmpty {
                Text(color)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColor.teal)
            }
        }
        .padding(12)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

#Preview {
    CurrentCarStrip(car: GarageCar(
        id: UUID(), ownerID: UUID(), carType: .owned,
        make: "Mazda", model: "MX-5", year: 2019, color: "Gray",
        nickname: nil, notes: nil, imageURL: nil, createdAt: .now, sortOrder: 0
    ))
    .padding()
    .background(AppColor.background)
}
