//
//  HomeView.swift
//  Apex
//
//  Personal / social landing page: a compact current-car strip, a small
//  challenge/status card, then a feed of friend activity. Static fake data.
//

import SwiftUI

struct HomeView: View {
    private let car = HomeSampleData.currentCar
    private let challenge = HomeSampleData.challenge
    private let activity = HomeSampleData.activity

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header

                    CurrentCarStrip(car: car)
                    ChallengeCard(challenge: challenge)

                    Text("Friend activity")
                        .font(.headline)
                        .foregroundStyle(AppColor.textMain)
                        .padding(.top, 4)

                    feed
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Apex")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AppColor.textMain)
                Text("Olney Drivers")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColor.textMuted)
            }

            Spacer()

            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 36, height: 36)

            Circle()
                .fill(AppColor.raised)
                .frame(width: 36, height: 36)
                .overlay(
                    Text("Y")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textMain)
                )
        }
        .padding(.top, 8)
    }

    private var feed: some View {
        VStack(spacing: 0) {
            ForEach(Array(activity.enumerated()), id: \.element.id) { index, item in
                ActivityFeedRow(item: item)
                if index < activity.count - 1 {
                    Divider().overlay(AppColor.border)
                }
            }
        }
    }
}

#Preview {
    HomeView()
        .preferredColorScheme(.dark)
}
