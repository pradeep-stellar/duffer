import AppKit
import DufferCore
import QuickLookThumbnailing

/// Small Quick Look thumbnails for the details and list views, cached per file version.
@MainActor
enum FileThumbnails {
    private static let cache = NSCache<NSString, NSImage>()

    static func thumbnail(for item: FileItem, points: CGFloat = 16) async -> NSImage? {
        let key = "\(item.url.path)|\(item.dateModified?.timeIntervalSince1970 ?? 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: points, height: points),
            scale: 2.0,
            representationTypes: .thumbnail
        )
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        cache.setObject(rep.nsImage, forKey: key)
        return rep.nsImage
    }
}
