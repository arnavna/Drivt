import Combine

//
//  AppColor.swift
//  Apex
//
//  Night Drive color palette. Single source of truth for app colors.
//
//  Usage rules:
//  - Red     = primary actions, active tab, camera, active game, map selections.
//  - Teal    = reserved strictly for the "car spotted" activity status
//              badges on the map — never a general accent.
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
    static let accentRed     = Color(hex: 0xFF0000)
    static let pressedRed    = Color(hex: 0xE00000)
    static let teal          = Color(hex: 0x18BFA3)
    static let garageBlue    = Color(hex: 0x4A8DFF)
    static let amber         = Color(hex: 0xFFB84D)
    static let successGreen  = Color(hex: 0x4CC96F)
    /// Neutral/informational — deliberately not amber (reserved for
    /// urgency/warnings, like the screen-photo detector's banner) or any
    /// other reserved accent. For states that are expected/normal and
    /// don't need the user to do anything about them, just be told —
    /// e.g. "you already spotted this car, so it won't earn game points,
    /// but posting is still fine." Muted and desaturated on purpose, so
    /// it reads calmer than every other accent in this palette.
    static let neutralInfo   = Color(hex: 0x8C94A6)

    // Text
    static let textMain  = Color(hex: 0xF7F2EA)
    static let textMuted = Color(hex: 0xA69A8D)
    static let textFaint = Color(hex: 0x6F665E)

    // Rarity — a dedicated ramp for `RarityTier`, deliberately not reusing
    // any color above: every existing accent already has a single fixed
    // meaning per the usage rules at the top of this file (red = primary
    // action, teal = car-spotted map badge, blue = garage, amber = urgency,
    // green = success),
    // and rarity is none of those. Ascends common -> ultra_rare from a
    // neutral gray up through blue/violet/magenta to gold, the same shape
    // most loot-rarity UIs use, so "common" reads as unremarkable and
    // "ultra rare" reads as the top prize without touching the reserved
    // green/red.
    static let rarityCommon    = Color(hex: 0x9C9488)
    static let rarityUncommon  = Color(hex: 0x5AC8FA)
    static let rarityEnthusiast = Color(hex: 0x6C7CFF)
    static let rarityRare      = Color(hex: 0xC77DFF)
    static let rarityVeryRare  = Color(hex: 0xE0529C)
    static let rarityUltraRare = Color(hex: 0xFFD54A)
}

extension RarityTier {
    /// The badge color for this tier — see the "Rarity" ramp in `AppColor`.
    var badgeColor: Color {
        switch self {
        case .common:     return AppColor.rarityCommon
        case .uncommon:   return AppColor.rarityUncommon
        case .enthusiast: return AppColor.rarityEnthusiast
        case .rare:       return AppColor.rarityRare
        case .veryRare:   return AppColor.rarityVeryRare
        case .ultraRare:  return AppColor.rarityUltraRare
        }
    }
}
