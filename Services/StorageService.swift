import Foundation
import Supabase
import UIKit
import Combine

/// Uploads images to Supabase Storage, following the `<userID>/<filename>`
/// path convention required by the storage RLS policies in `schema.sql`.
struct StorageService {
    enum Bucket: String {
        case carImages  = "car-images"
        case spotImages = "spot-images"
    }

    enum StorageServiceError: LocalizedError {
        case imageEncodingFailed
        var errorDescription: String? {
            switch self {
            case .imageEncodingFailed: return "Couldn't prepare the photo for upload."
            }
        }
    }

    /// Longest side an uploaded photo is downscaled to before encoding.
    /// These images are shown at card/thumbnail sizes throughout the app
    /// (see `LazyImage` call sites) — 1200px comfortably covers the
    /// largest of those (a full-width car detail hero) without shipping
    /// multi-thousand-pixel camera originals that only ever get shrunk
    /// client-side. Supabase Storage's Image Transformation add-on (which
    /// would otherwise resize server-side, on download) is Pro-tier only
    /// and unavailable on this project — see `URL+SupabaseThumbnail.swift`
    /// — so this upload-time cap is the only lever that actually controls
    /// egress: every download of this object ships exactly these bytes,
    /// at every size it's ever displayed.
    private static let maxUploadDimension: CGFloat = 1200

    /// Uploads `image` to `<bucket>/<currentUserID>/<filename>` and returns
    /// a cache-busted public URL. Pass a unique `filename` (e.g. containing
    /// a UUID) — uploads use `upsert: true`, so a reused name overwrites.
    /// Resolves the signed-in user itself, so callers (views) never need to
    /// touch the raw `supabase` client.
    func upload(_ image: UIImage, to bucket: Bucket, filename: String) async throws -> String {
        let scaled = Self.resized(image, maxDimension: Self.maxUploadDimension)
        guard let data = scaled.jpegData(compressionQuality: 0.7) else {
            throw StorageServiceError.imageEncodingFailed
        }

        let userID = try await supabase.auth.session.user.id
        let path = "\(userID.uuidString.lowercased())/\(filename)"

        try await supabase.storage
            .from(bucket.rawValue)
            .upload(
                path,
                data: data,
                options: FileOptions(contentType: "image/jpeg", upsert: true)
            )

        let publicURL = try supabase.storage.from(bucket.rawValue).getPublicURL(path: path)
        return "\(publicURL.absoluteString)?t=\(Int(Date().timeIntervalSince1970))"
    }

    /// Same approach as `CarRecognitionService.resized` — redrawing into a
    /// fresh bitmap (rather than resizing in place) also strips EXIF/
    /// location metadata the original `UIImage` would otherwise carry
    /// through to Storage.
    private static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide > maxDimension else { return image }

        let scale = maxDimension / longestSide
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
