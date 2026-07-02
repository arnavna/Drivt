import SwiftUI

// Color(hex:) is defined in Features/Games/GamesMockData.swift (same module).
// Do not redefine it here.

// MARK: - Local theme colors

enum GAC {
    static let bg        = Color(hex: "0D0C0A")
    static let surface   = Color(hex: "18140F")
    static let raised    = Color(hex: "211B14")
    static let border    = Color(hex: "33281E")
    static let orange    = Color(hex: "FF5538")
    static let textMain  = Color(hex: "F7F2EA")
    static let textMuted = Color(hex: "A69A8D")
    static let textFaint = Color(hex: "6F665E")
    static let amber     = Color(hex: "FFB84D")
    static let blue      = Color(hex: "4A8DFF")
    static let green     = Color(hex: "4CC96F")
}

// MARK: - Models

struct GarageUser {
    let initials: String
    let name: String
    let handle: String
    let joinedLabel: String
}

struct GarageStats {
    let spotted: Int
    let cars: Int
    let friends: Int
}

enum CarSilhouetteType {
    case sedan, suv, minivan, sportsCar, pickupTruck
}

struct GarageCar: Identifiable {
    let id = UUID()
    let year: String
    let make: String
    let model: String
    let detail: String
    let tag: String
    let silhouette: CarSilhouetteType
    let mods: [CarMod]
    let specs: CarSpecs
}

struct CarMod: Identifiable {
    let id = UUID()
    let name: String
    let category: String
}

struct CarSpecs {
    let engine: String
    let transmission: String
    let color: String
}

struct DreamCar: Identifiable {
    let id = UUID()
    let make: String
    let model: String
    let note: String
    let silhouette: CarSilhouetteType
}

struct SpottedCarEntry: Identifiable {
    let id = UUID()
    let make: String
    let model: String
    let location: String
    let rarity: SpotRarity
    let silhouette: CarSilhouetteType
}

enum SpotRarity {
    case common, rare, newSpot

    var label: String {
        switch self {
        case .common:  return "Common"
        case .rare:    return "Rare"
        case .newSpot: return "New spot"
        }
    }

    var color: Color {
        switch self {
        case .common:  return GAC.textFaint
        case .rare:    return GAC.amber
        case .newSpot: return GAC.green
        }
    }
}

// MARK: - Mock Data

enum GarageMockData {
    static let user = GarageUser(
        initials: "SK",
        name: "Sujan K.",
        handle: "@sujan",
        joinedLabel: "joined Apr 2026"
    )

    static let stats = GarageStats(spotted: 142, cars: 3, friends: 18)

    static let myCars: [GarageCar] = [
        GarageCar(
            year: "2019", make: "Mazda", model: "MX-5",
            detail: "Soul Red · 6-speed manual",
            tag: "Daily driver",
            silhouette: .sportsCar,
            mods: [
                CarMod(name: "Tein coilovers",    category: "Suspension"),
                CarMod(name: "Enkei RPF1 wheels", category: "Wheels"),
                CarMod(name: "Cat-back exhaust",  category: "Exhaust"),
                CarMod(name: "Cold air intake",   category: "Intake"),
            ],
            specs: CarSpecs(engine: "2.0L I4", transmission: "6-speed manual", color: "Soul Red")
        ),
        GarageCar(
            year: "2021", make: "Ford", model: "F-150",
            detail: "Blue · weekend hauler",
            tag: "Family car",
            silhouette: .pickupTruck,
            mods: [],
            specs: CarSpecs(engine: "3.5L EcoBoost V6", transmission: "10-speed auto", color: "Blue")
        ),
    ]

    static let dreamCars: [DreamCar] = [
        DreamCar(make: "Porsche", model: "911 GT3",  note: "992 · the someday car",        silhouette: .sportsCar),
        DreamCar(make: "Nissan",  model: "GT-R R34", note: "Bayside Blue · favorite spot", silhouette: .sedan),
        DreamCar(make: "Toyota",  model: "Supra",    note: "Mk4 · poster car",             silhouette: .sportsCar),
    ]

    static let spottedCars: [SpottedCarEntry] = [
        SpottedCarEntry(make: "Honda",  model: "Civic Si",   location: "near Georgia Ave", rarity: .common,  silhouette: .sedan),
        SpottedCarEntry(make: "Subaru", model: "WRX",        location: "in Olney",         rarity: .common,  silhouette: .sedan),
        SpottedCarEntry(make: "BMW",    model: "M3",         location: "near Rockville",   rarity: .rare,    silhouette: .sedan),
        SpottedCarEntry(make: "Audi",   model: "RS5",        location: "near UMD",         rarity: .rare,    silhouette: .sportsCar),
        SpottedCarEntry(make: "VW",     model: "Golf GTI",   location: "downtown",         rarity: .common,  silhouette: .sportsCar),
        SpottedCarEntry(make: "Subaru", model: "Crosstrek",  location: "spotted by Ronald", rarity: .newSpot, silhouette: .suv),
        SpottedCarEntry(make: "Honda",  model: "Odyssey",    location: "near the school",  rarity: .common,  silhouette: .minivan),
    ]
}
