import AVFoundation
import DufferCore
import ImageIO
import PDFKit

/// Extra facts shown under the preview: image EXIF, PDF info, and audio/video tags and duration.
enum PreviewMetadata {
    static func rows(for item: FileItem) async -> [(label: String, value: String)] {
        guard !item.isFolderContainer, let type = item.contentType else { return [] }
        if type.conforms(to: .image) { return imageRows(item.url) }
        if type.conforms(to: .pdf) { return pdfRows(item.url) }
        if type.conforms(to: .movie) || type.conforms(to: .audio) { return await mediaRows(item.url) }
        return []
    }

    private static func imageRows(_ url: URL) -> [(label: String, value: String)] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [] }
        var rows: [(label: String, value: String)] = []
        if let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            rows.append(("Dimensions", "\(w) × \(h)"))
        }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let camera = [tiff?[kCGImagePropertyTIFFMake] as? String, tiff?[kCGImagePropertyTIFFModel] as? String]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !camera.isEmpty { rows.append(("Camera", camera)) }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        if let taken = exif?[kCGImagePropertyExifDateTimeOriginal] as? String { rows.append(("Taken", taken)) }
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            let signedLat = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat
            let signedLon = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon
            rows.append(("Location", String(format: "%.5f, %.5f", signedLat, signedLon)))
        }
        return rows
    }

    private static func pdfRows(_ url: URL) -> [(label: String, value: String)] {
        guard let doc = PDFDocument(url: url) else { return [] }
        var rows: [(label: String, value: String)] = [("Pages", "\(doc.pageCount)")]
        let attrs = doc.documentAttributes
        if let title = attrs?[PDFDocumentAttribute.titleAttribute] as? String, !title.isEmpty { rows.append(("Title", title)) }
        if let author = attrs?[PDFDocumentAttribute.authorAttribute] as? String, !author.isEmpty { rows.append(("Author", author)) }
        return rows
    }

    private static func mediaRows(_ url: URL) async -> [(label: String, value: String)] {
        let asset = AVURLAsset(url: url)
        var rows: [(label: String, value: String)] = []
        if let duration = try? await asset.load(.duration), duration.isNumeric {
            let seconds = Int(duration.seconds.rounded())
            rows.append(("Duration", String(format: "%d:%02d", seconds / 60, seconds % 60)))
        }
        let tracks = try? await asset.loadTracks(withMediaType: .video)
        if let track = tracks?.first, let size = try? await track.load(.naturalSize), size != .zero {
            rows.append(("Dimensions", "\(Int(size.width)) × \(Int(size.height))"))
        }
        if let items = try? await asset.load(.commonMetadata) {
            let labels = ["title": "Title", "artist": "Artist", "albumName": "Album"]
            for item in items {
                guard let key = item.commonKey?.rawValue, let label = labels[key],
                      let value = try? await item.load(.stringValue), !value.isEmpty else { continue }
                rows.append((label, value))
            }
        }
        return rows
    }
}
