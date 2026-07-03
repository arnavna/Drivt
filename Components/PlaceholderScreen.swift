import Combine

//
//  PlaceholderScreen.swift
//  Apex
//
//  Lightweight stand-in for tabs that aren't built yet. Teammates
//  assigned a feature replace this in RootTabView with their real view.
//

import SwiftUI

struct PlaceholderScreen: View {
    let title: String
    let systemImage: String

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(AppColor.textFaint)
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(AppColor.textMain)
                Text("Not built yet")
                    .font(.footnote)
                    .foregroundStyle(AppColor.textMuted)
            }
        }
    }
}

#Preview {
    PlaceholderScreen(title: "Garage", systemImage: "car.2.fill")
}
