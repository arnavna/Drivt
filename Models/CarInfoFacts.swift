import Foundation
import Combine

/// Static enthusiast facts shown on a car's detail screen. Not persisted —
/// looked up locally by make/model via `CarInfoService`. All fields
/// optional so a partial match (e.g. only `funFacts` known) still renders.
struct CarInfoFacts: Sendable, Equatable {
    var firstReleased: String?
    var topSpeed: String?
    var unitsSold: String?
    var profitabilityNote: String?
    var funFacts: String?
    var typicalMileage: String?
    var engineSummary: String?
    var bodyStyle: String?

    var hasAnyFact: Bool {
        firstReleased != nil || topSpeed != nil || unitsSold != nil
            || profitabilityNote != nil || funFacts != nil
            || typicalMileage != nil || engineSummary != nil || bodyStyle != nil
    }
}
