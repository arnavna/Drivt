import Foundation
import Combine
import SwiftUI

/// Static option lists backing the make/color searchable pickers in the
/// spot confirmation flow. Real manufacturers/colors only — never invented
/// placeholder brands.
enum CarCatalog {
    /// Common real car makes, merged with `CarDefinitionService`'s live
    /// `car_definitions` makes by the caller — this covers brands the
    /// catalog doesn't have specific model entries for yet, so the make
    /// picker is never limited to only what's already been catalogued.
    static let supplementalMakes: [String] = [
        "Acura", "Alfa Romeo", "Aston Martin", "Audi", "Bentley", "BMW",
        "Bugatti", "Buick", "Cadillac", "Chevrolet", "Chrysler", "Dodge",
        "Ferrari", "Fiat", "Ford", "Genesis", "GMC", "Honda", "Hyundai",
        "Infiniti", "Jaguar", "Jeep", "Kia", "Lamborghini", "Land Rover",
        "Lexus", "Lincoln", "Lotus", "Maserati", "Mazda", "McLaren",
        "Mercedes-Benz", "MINI", "Mitsubishi", "Nissan", "Pagani",
        "Polestar", "Pontiac", "Porsche", "Ram", "Rivian", "Rolls-Royce",
        "Saab", "Scion", "Smart", "Subaru", "Suzuki", "Tesla", "Toyota",
        "Volkswagen", "Volvo",
    ]

    /// Real, common car exterior colors — there's no DB source for color,
    /// so this is a plain static list rather than a catalog query.
    static let colors: [String] = [
        "White", "Black", "Silver", "Gray", "Red", "Blue", "Green",
        "Yellow", "Orange", "Brown", "Beige", "Gold", "Purple", "Maroon",
        "Navy", "Teal", "Charcoal", "Bronze", "Champagne", "Pearl White",
        "Matte Black",
    ]

    /// Maps each predefined color name to its display `Color` for swatch
    /// rendering and styled text. Order matches `colors` above.
    static let colorSwatchMap: [(name: String, color: Color)] = [
        ("White",       Color(hex: 0xF0F0F0)),
        ("Black",       Color(hex: 0x1C1C1E)),
        ("Silver",      Color(hex: 0xB0B0B0)),
        ("Gray",        Color(hex: 0x808080)),
        ("Red",         Color(hex: 0xCC0000)),
        ("Blue",        Color(hex: 0x1A3FBF)),
        ("Green",       Color(hex: 0x2E7D32)),
        ("Yellow",      Color(hex: 0xF5C800)),
        ("Orange",      Color(hex: 0xE8620A)),
        ("Brown",       Color(hex: 0x795548)),
        ("Beige",       Color(hex: 0xD4C5A9)),
        ("Gold",        Color(hex: 0xCFA820)),
        ("Purple",      Color(hex: 0x7B1FA2)),
        ("Maroon",      Color(hex: 0x800000)),
        ("Navy",        Color(hex: 0x001F5B)),
        ("Teal",        Color(hex: 0x00796B)),
        ("Charcoal",    Color(hex: 0x36454F)),
        ("Bronze",      Color(hex: 0xCD7F32)),
        ("Champagne",   Color(hex: 0xF7E7CE)),
        ("Pearl White", Color(hex: 0xEEEDE8)),
        ("Matte Black", Color(hex: 0x2A2A2A)),
    ]

    /// Merges the live catalog's makes with `supplementalMakes`, deduping
    /// case-insensitively (the catalog's casing wins on a collision) and
    /// sorting alphabetically.
    static func mergedMakes(catalogMakes: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for make in catalogMakes + supplementalMakes {
            guard seen.insert(make.lowercased()).inserted else { continue }
            result.append(make)
        }
        return result.sorted()
    }
}
