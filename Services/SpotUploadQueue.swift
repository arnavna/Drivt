import Foundation
import UIKit
import Combine

/// One offline spot, captured while the network was unreachable — see
/// `CameraSpottingViewModel.uploadAndRecognize`'s offline fork. Purely
/// local: never sent as-is, only used to reconstruct the real
/// `SpotService.createSpot` call once connectivity returns.
struct DraftSpot: Codable, Identifiable {
    let id: UUID
    /// Filename only (not a full path) — resolved against `SpotUploadQueue`'s
    /// own `directory` at read time, so a reinstall/sandbox-path change
    /// between saving and flushing can't produce a stale absolute path.
    let imageFileName: String
    let createdAt: Date
    let latitude: Double?
    let longitude: Double?
    let locationLabel: String
    let userID: UUID
    var make: String?
    var model: String?
}

/// Persistent outbox for spots captured with no network available. Saves
/// the full-resolution photo + whatever metadata is available (GPS,
/// timestamp, user-typed make/model or neither) to the Documents
/// directory — durable across relaunches, unlike `JSONDiskCache`'s
/// `Library/Caches` store, which the OS can purge under disk pressure
/// before a draft ever gets a chance to upload.
///
/// No automatic upload of any kind — a queued draft sits here inert until
/// the user explicitly reviews it (see `dequeueForReview`, driven by the
/// Notification Center-launched carousel in `CameraSpottingViewModel`).
/// This used to also flush automatically the moment `NetworkMonitor`
/// reported reconnection (a `Combine` subscription in `init`, calling a
/// `flushPendingUploads()` that posted straight to Supabase as a
/// manual/unverified, no-points spot). That background path was removed
/// entirely — it was uploading spots the user never got a chance to see,
/// silently, the instant the app came back online, even with Notification
/// Center never opened. The review carousel is now the *only* path a
/// queued draft can leave this queue through.
@MainActor
final class SpotUploadQueue: ObservableObject {
    static let shared = SpotUploadQueue()

    @Published private(set) var pendingDrafts: [DraftSpot] = []

    private let fileManager = FileManager.default
    private let directory: URL
    private let indexURL: URL

    private init() {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = documents.appendingPathComponent("PendingSpots", isDirectory: true)
        indexURL = directory.appendingPathComponent("index.json")
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        pendingDrafts = Self.loadIndex(at: indexURL)
    }

    /// Saves `image` + metadata to disk and queues it for later upload.
    /// Never throws — a failure here (e.g. disk full) just means the draft
    /// is lost, same outcome as having no offline path at all. Returns the
    /// saved `DraftSpot` so the caller can show its id in the confirmation UI.
    @discardableResult
    func enqueue(
        image: UIImage,
        latitude: Double?,
        longitude: Double?,
        locationLabel: String,
        userID: UUID,
        make: String?,
        model: String?
    ) -> DraftSpot? {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        let id = UUID()
        let fileName = "\(id.uuidString).jpg"
        let fileURL = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }
        // Large photos sitting in an outbox shouldn't bloat the user's
        // iCloud/iTunes device backup — they're transient, re-derivable
        // from nothing once uploaded (or just lost if never uploaded).
        var excludedURL = fileURL
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? excludedURL.setResourceValues(resourceValues)

        let draft = DraftSpot(
            id: id,
            imageFileName: fileName,
            createdAt: Date(),
            latitude: latitude,
            longitude: longitude,
            locationLabel: locationLabel,
            userID: userID,
            make: make,
            model: model
        )
        pendingDrafts.append(draft)
        saveIndex()
        return draft
    }

    /// Called from the "Offline Spot Saved!" confirmation screen if the
    /// user optionally types in a make/model after the draft's already
    /// been written to disk — see `CameraSpottingViewModel`.
    func updateDraft(id: UUID, make: String?, model: String?) {
        guard let index = pendingDrafts.firstIndex(where: { $0.id == id }) else { return }
        pendingDrafts[index].make = make
        pendingDrafts[index].model = model
        saveIndex()
    }

    /// Removes `draft` from the queue and returns its saved photo, for the
    /// Notification Center-launched review carousel (see
    /// `CameraSpottingViewModel.reviewOfflineDraft`) — that flow re-runs the
    /// full live upload/recognize/confirm pipeline itself, so this draft's
    /// queued copy (image file + index entry) isn't needed once handed off.
    /// `nil` if the draft's already gone — with no background flush left to
    /// race against, that should only happen if the file itself is somehow
    /// missing/corrupt.
    func dequeueForReview(_ draft: DraftSpot) -> UIImage? {
        guard let image = loadImage(for: draft) else { return nil }
        remove(draft)
        return image
    }

    private func loadImage(for draft: DraftSpot) -> UIImage? {
        let fileURL = directory.appendingPathComponent(draft.imageFileName)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return UIImage(data: data)
    }

    private func remove(_ draft: DraftSpot) {
        let fileURL = directory.appendingPathComponent(draft.imageFileName)
        try? fileManager.removeItem(at: fileURL)
        pendingDrafts.removeAll { $0.id == draft.id }
        saveIndex()
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder().encode(pendingDrafts) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private static func loadIndex(at url: URL) -> [DraftSpot] {
        guard let data = try? Data(contentsOf: url),
              let drafts = try? JSONDecoder().decode([DraftSpot].self, from: data)
        else { return [] }
        return drafts
    }
}
