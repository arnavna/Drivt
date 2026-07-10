import Foundation
import Combine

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
