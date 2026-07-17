import Combine

//
//  AppSpinner.swift
//  Apex
//
//  Reusable loading spinner — rotating SF Symbol with an optional
//  status message below it. Rotation restarts from 0 on appear and
//  is cleared on disappear so it doesn't keep animating (and drawing
//  power) once the view is off-screen.
//

import SwiftUI

struct AppSpinner: View {
    var size: CGFloat = 48
    var message: String? = nil

    @State private var isRotating = false

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(AppColor.textMain)
                .rotationEffect(.degrees(isRotating ? 360 : 0))
                .animation(
                    isRotating
                        ? .linear(duration: 1.2).repeatForever(autoreverses: false)
                        : .default,
                    value: isRotating
                )

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .onAppear { isRotating = true }
        .onDisappear { isRotating = false }
    }
}

#Preview {
    ZStack {
        AppColor.background.ignoresSafeArea()
        AppSpinner(message: "Loading garage…")
    }
}
