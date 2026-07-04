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

    /// Uploads `image` to `<bucket>/<currentUserID>/<filename>` and returns
    /// a cache-busted public URL. Pass a unique `filename` (e.g. containing
    /// a UUID) — uploads use `upsert: true`, so a reused name overwrites.
    /// Resolves the signed-in user itself, so callers (views) never need to
    /// touch the raw `supabase` client.
    func upload(_ image: UIImage, to bucket: Bucket, filename: String) async throws -> String {
        guard let data = image.jpegData(compressionQuality: 0.85) else {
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
}
