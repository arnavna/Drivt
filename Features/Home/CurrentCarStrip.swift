//
//  CurrentCarStrip.swift
//  Apex
//
//  Compact daily-driver strip for the top of Home.
//

import SwiftUI

struct CurrentCarStrip: View {
    let car: CurrentCar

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
                Text("\(car.year) \(car.model)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textMain)
            }

            Spacer(minLength: 8)

            Text(car.location)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppColor.teal)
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
    CurrentCarStrip(car: HomeSampleData.currentCar)
        .padding()
        .background(AppColor.background)
}
