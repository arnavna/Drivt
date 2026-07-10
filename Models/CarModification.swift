import Foundation
import Combine

// MARK: - Modification type enum

enum ModificationType: String, CaseIterable, Codable, Sendable {
    case wheels     = "wheels"
    case exhaust    = "exhaust"
    case suspension = "suspension"
    case tune       = "tune"
    case intake     = "intake"
    case brakes     = "brakes"
    case bodyKit    = "body_kit"
    case wrapPaint  = "wrap_paint"
    case tint       = "tint"
    case interior   = "interior"
    case audio      = "audio"
    case other      = "other"

    var displayName: String {
        switch self {
        case .wheels:     return "Wheels"
        case .exhaust:    return "Exhaust"
        case .suspension: return "Suspension"
        case .tune:       return "Tune"
        case .intake:     return "Intake"
        case .brakes:     return "Brakes"
        case .bodyKit:    return "Body Kit"
        case .wrapPaint:  return "Wrap / Paint"
        case .tint:       return "Tint"
        case .interior:   return "Interior"
        case .audio:      return "Audio"
        case .other:      return "Other"
        }
    }

    var symbolName: String {
        switch self {
        case .wheels:     return "circle.circle"
        case .exhaust:    return "smoke"
        case .suspension: return "arrow.up.and.down"
        case .tune:       return "slider.horizontal.3"
        case .intake:     return "wind"
        case .brakes:     return "octagon"
        case .bodyKit:    return "car.side"
        case .wrapPaint:  return "paintbrush.fill"
        case .tint:       return "eyeglasses"
        case .interior:   return "sparkles"
        case .audio:      return "speaker.wave.2"
        case .other:      return "wrench.adjustable"
        }
    }
}

// MARK: - Model

/// A row in `car_modifications`. `type` stores the raw string of
/// `ModificationType`; `notes` is optional brand / part info.
struct CarModification: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let carID: UUID
    let ownerID: UUID
    let type: ModificationType
    var notes: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case carID    = "car_id"
        case ownerID  = "owner_id"
        case type
        case notes
        case createdAt = "created_at"
    }
}
