import Foundation

/// Generic file-based JSON cache for "stale-while-revalidate" text caching —
/// a view model hydrates from this (off the main thread) at init, then
/// overwrites it once a fresh network load resolves. One file per key under
/// `Library/Caches/data-cache/`, so the OS can evict it under storage
/// pressure and it's never included in backups.
///
/// All file I/O runs on a dedicated background queue, never the caller's
/// thread — `save`/`clear` are fire-and-forget, `load` suspends via
/// `withCheckedContinuation` so callers (`@MainActor` view model inits) never
/// block waiting on disk. A corrupt/undecodable file is treated the same as
/// a cache miss: deleted and `nil` returned, so a bad write can never wedge
/// future launches.
///
/// Deliberately not SwiftData/UserDefaults — see the Home-screen caching
/// plan: models here are already `Codable` DTOs mirroring Supabase rows, so
/// a plain encode/decode-to-disk keeps the cache layer as thin as the
/// service layer it sits behind.
struct JSONDiskCache {
    static let shared = JSONDiskCache()

    private let directory: URL
    private let queue = DispatchQueue(label: "com.stealthstartup.jsondiskcache", qos: .utility)

    private init() {
        directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("data-cache", isDirectory: true)
    }

    /// Fire-and-forget — encodes and writes on the background queue.
    /// Callers never wait on this, so a slow/failing write can't stall a
    /// load path that's also racing to save fresh data.
    func save<T: Encodable>(_ value: T, key: String) {
        queue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
            try? data.write(to: self.fileURL(for: key), options: .atomic)
        }
    }

    /// Suspends (never blocks the calling thread) while the read + decode
    /// happens on the background queue. Any failure — missing file, corrupt
    /// data, a schema change that no longer decodes — is logged, the file is
    /// deleted, and this returns `nil` so the caller falls back to its
    /// normal network fetch instead of ever getting stuck.
    func load<T: Decodable>(_ type: T.Type, key: String) async -> T? {
        await withCheckedContinuation { continuation in
            queue.async {
                let url = self.fileURL(for: key)
                guard let data = try? Data(contentsOf: url) else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    let value = try JSONDecoder().decode(type, from: data)
                    continuation.resume(returning: value)
                } catch {
                    print("[JSONDiskCache] Failed to decode cache for key \"\(key)\": \(error). Deleting corrupted file.")
                    try? FileManager.default.removeItem(at: url)
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Called on sign-out so a cache written under one account's key can
    /// never be read back for a different one signing in on the same device.
    /// Fire-and-forget, same reasoning as `save`.
    func clear(key: String) {
        queue.async {
            try? FileManager.default.removeItem(at: self.fileURL(for: key))
        }
    }

    private func fileURL(for key: String) -> URL {
        directory.appendingPathComponent("\(key).json")
    }
}
