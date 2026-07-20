import SwiftUI

// Color(hex:) is defined in Features/Games/GamesMockData.swift (same module).
// Do not redefine it here.

// MARK: - Local theme colors
//
// Mirrors Components/Theme/AppColor.swift's Night Drive palette. Garage was
// built before AppColor existed; kept as a local alias so existing Garage
// files don't all need touching, but the values must stay in sync —
// EXCEPT `textMuted`/`textFaint` below, which Garage intentionally
// brightened ahead of AppColor (see their own comment) as a first step
// toward the upcoming app-wide black/white theme.

enum GAC {
    static let bg        = Color(hex: "0D0C0A")
    static let surface   = Color(hex: "18140F")
    static let raised    = Color(hex: "211B14")
    static let border    = Color(hex: "33281E")
    static let orange    = Color(hex: "FF0000")
    static let textMain  = Color(hex: "F7F2EA")
    // Brightened from AppColor's A69A8D/6F665E — the originals read as
    // near-invisible against `bg`/`raised` (esp. textFaint, used for
    // captions/timestamps/section labels throughout Garage). Bumped enough
    // to be comfortably legible on near-black, and intentionally nudged
    // more neutral/less brown than AppColor's warm-gray, anticipating the
    // upcoming black/white theme so Garage doesn't need a second pass.
    static let textMuted = Color(hex: "BFB6AA")
    static let textFaint = Color(hex: "938A7E")
    static let amber     = Color(hex: "FFB84D")
    static let blue      = Color(hex: "4A8DFF")
    static let green     = Color(hex: "4CC96F")
}

// MARK: - Car silhouette

enum CarSilhouetteType {
    case sedan, suv, minivan, sportsCar, pickupTruck
}

extension CarSilhouetteType {
    /// Best-effort guess at a body style from make/model text. Real cars
    /// don't carry a curated silhouette from the DB — this just picks a
    /// reasonable placeholder shape until real photos/3D models exist.
    static func infer(make: String, model: String) -> CarSilhouetteType {
        let text = "\(make) \(model)".lowercased()

        let truckKeywords = [
            "f-150", "f150", "f-250", "silverado", "sierra", "ram 1500",
            "tacoma", "tundra", "ranger", "colorado", "frontier", "gladiator",
        ]
        let minivanKeywords = ["odyssey", "sienna", "pacifica", "carnival", "sedona"]
        let suvKeywords = [
            "suv", "crosstrek", "outback", "cr-v", "crv", "rav4", "explorer",
            "highlander", "4runner", "wrangler", "tahoe", "suburban", "pilot",
            "telluride", "palisade", "x5", "x3", "q5", "q7", "grand cherokee",
        ]
        let sportsKeywords = [
            "gt3", "gt-r", "gtr", "supra", "mx-5", "miata", "corvette", "911",
            "m3", "m4", "wrx", "sti", "civic si", "type r", "gti", "rs5", "rs6",
            "amg", "mustang", "camaro", "z4", "brz", " 86", "aventador", "huracan",
        ]

        if truckKeywords.contains(where: text.contains) { return .pickupTruck }
        if minivanKeywords.contains(where: text.contains) { return .minivan }
        if sportsKeywords.contains(where: text.contains) { return .sportsCar }
        if suvKeywords.contains(where: text.contains) { return .suv }
        return .sedan
    }
}
