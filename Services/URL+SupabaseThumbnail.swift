import UIKit

/// Mirrors Supabase Storage's `render/image` `resize` query param. Kept
/// around (unused by `supabaseThumbnail` for now) so call sites and the
/// signature don't have to change if Image Transformation ever becomes
/// available on this project's plan again.
enum SupabaseImageResize: String {
    case cover
    case contain
}

extension URL {
    /// Was a rewrite into Supabase Storage's `render/image` endpoint for
    /// server-side downsizing. That endpoint is a **Pro-tier add-on** —
    /// confirmed unavailable on this project's Free tier via the Supabase
    /// dashboard. It doesn't hard-404 when called anyway; it appears to
    /// silently serve the original, untransformed object back with a 200,
    /// ignoring the width/height/quality params it can't honor — which is
    /// why images kept loading correctly even while this "fix" was doing
    /// nothing for egress.
    ///
    /// Now an inert pass-through: returns the URL unchanged. The real fix
    /// moved to the **upload** side (see `StorageService`/`UserService`) —
    /// downscaling and compressing on-device before the bytes ever reach
    /// Storage, so there's nothing oversized to serve regardless of which
    /// tier the project is on. This function's signature is left in place
    /// (unused `quality`/`resize`/`scale` params) purely so none of its
    /// call sites need to change again if the add-on is ever purchased —
    /// re-enabling it later is restoring the old query-building body, not a
    /// call-site migration.
    func supabaseThumbnail(
        width: Int,
        height: Int,
        quality: Int = 65,
        resize: SupabaseImageResize = .cover,
        scale: CGFloat = UIScreen.main.scale
    ) -> URL {
        self
    }
}
