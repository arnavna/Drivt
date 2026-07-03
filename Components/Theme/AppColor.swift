import Combine

//
//  AppColor.swift
//  Apex
//
//  Night Drive color palette. Single source of truth for app colors.
//
//  Usage rules:
//  - Orange  = primary actions, active tab, camera, active game.
//  - Teal    = map / local / nearby activity (spots).
//  - Blue    = garage / catalog / car info.
//  - Amber   = timed events / urgency.
//  - Green   = success / completion only.
//  Keep most UI dark, warm, and restrained.
//

import SwiftUI

enum AppColor {
    // Surfaces
    static let background = Color(hex: 0x0D0C0A)
    static let surface    = Color(hex: 0x18140F)
    static let raised     = Color(hex: 0x211B14)
    static let border     = Color(hex: 0x33281E)

    // Accents
    static let brakeOrange   = Color(hex: 0xFF5538)
    static let pressedOrange = Color(hex: 0xE9472E)
    static let teal          = Color(hex: 0x18BFA3)
    static let garageBlue    = Color(hex: 0x4A8DFF)
    static let amber         = Color(hex: 0xFFB84D)
    static let successGreen  = Color(hex: 0x4CC96F)

    // Text
    static let textMain  = Color(hex: 0xF7F2EA)
    static let textMuted = Color(hex: 0xA69A8D)
    static let textFaint = Color(hex: 0x6F665E)
}
