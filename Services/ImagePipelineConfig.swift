import Nuke

/// Swaps `ImagePipeline.shared` (used by every `LazyImage` call site) from
/// Nuke's default `URLCache`-backed disk layer to an aggressive `DataCache`.
///
/// Supabase Storage objects are served with `Cache-Control: max-age=3600`,
/// so the default `URLCache` re-downloads every image an hour later even
/// though upload paths are immutable (edits get a fresh cache-busted URL —
/// see `StorageService.upload`). `DataCache` keys purely by URL and ignores
/// that TTL, so an already-downloaded image is never re-fetched.
enum ImagePipelineConfig {
    /// `DataCache(name:)` touches disk (resolves/creates the cache
    /// directory), so this builds it off the main thread and only hops back
    /// to swap in `ImagePipeline.shared` once it's ready — called from
    /// `StealthStartupApp.init()`, which must stay non-blocking. The very
    /// first `LazyImage` requests fired before this completes (a handful of
    /// milliseconds) just run through Nuke's stock default pipeline; once
    /// this lands, every request after it gets the `DataCache`-backed one.
    static func configure() {
        Task.detached(priority: .userInitiated) {
            let dataCache = try? DataCache(name: "com.stealthstartup.imagecache")
            dataCache?.sizeLimit = 100 * 1024 * 1024 // 100 MB, LRU-evicted

            var configuration = ImagePipeline.Configuration.withDataCache
            configuration.dataCache = dataCache
            configuration.dataCachePolicy = .automatic
            let pipeline = ImagePipeline(configuration: configuration)

            await MainActor.run {
                ImagePipeline.shared = pipeline
            }
        }
    }
}
