import Foundation

/// Local, static car-facts lookup — no external car database for MVP.
/// Matches on normalized make+model; returns `nil` when nothing matches,
/// so the UI can show a clean "More info coming soon" state.
enum CarInfoService {
    static func facts(make: String, model: String) -> CarInfoFacts? {
        catalog[normalize(make: make, model: model)]
    }

    private static func normalize(make: String, model: String) -> String {
        "\(make) \(model)".lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let catalog: [String: CarInfoFacts] = [
        normalize(make: "Honda", model: "Civic Si"): CarInfoFacts(
            firstReleased: "1984",
            topSpeed: "approx. 137 mph",
            funFacts: "Practical enthusiast car, manual-focused trims, common at meets.",
            bodyStyle: "Sedan / coupe"
        ),
        normalize(make: "Subaru", model: "WRX"): CarInfoFacts(
            firstReleased: "1992 (globally)",
            topSpeed: "approx. 155 mph",
            funFacts: "Rally heritage, AWD, popular mod platform.",
            bodyStyle: "Sedan"
        ),
        normalize(make: "BMW", model: "M3"): CarInfoFacts(
            firstReleased: "1986",
            topSpeed: "approx. 155 mph (limited)",
            funFacts: "Benchmark sports sedan/coupe, track-focused history.",
            bodyStyle: "Sedan / coupe"
        ),
    ]
}
