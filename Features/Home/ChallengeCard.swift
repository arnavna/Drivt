//
//  ChallengeCard.swift
//  Apex
//
//  Small status card showing progress on the active challenge.
//

import SwiftUI

struct ChallengeCard: View {
    let challenge: HomeChallenge

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(challenge.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.textMain)
                Spacer()
                Text("Ends in \(challenge.endsIn)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColor.amber)
            }

            ProgressBar(fraction: challenge.fraction)

            Text("\(challenge.progress) of \(challenge.total) spots")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppColor.textMuted)
        }
        .padding(14)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

private struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppColor.raised)
                Capsule()
                    .fill(AppColor.brakeOrange)
                    .frame(width: geo.size.width * max(0, min(1, fraction)))
            }
        }
        .frame(height: 6)
    }
}

#Preview {
    ChallengeCard(challenge: HomeSampleData.challenge)
        .padding()
        .background(AppColor.background)
}
