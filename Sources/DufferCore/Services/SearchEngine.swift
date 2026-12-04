import Foundation

public struct SearchQuery: Sendable {
    public let raw: String
    public let textTerm: String
    public let extensions: Set<String>
    public let minSizeBytes: Int64?
    public let maxSizeBytes: Int64?
    public let kindFilter: KindFilter?

    public enum KindFilter: String, Sendable {
        case folder
        case file
    }

    public init(raw: String) {
        self.raw = raw
        var textParts: [String] = []
        var exts: Set<String> = []
        var minSize: Int64?
        var maxSize: Int64?
        var kind: KindFilter?

        let tokens = raw.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("ext:") {
                let val = String(lower.dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if !val.isEmpty { exts.insert(val) }
            } else if lower.hasPrefix("kind:") {
                let val = String(lower.dropFirst(5))
                if val == "folder" || val == "dir" { kind = .folder }
                else if val == "file" { kind = .file }
            } else if lower.hasPrefix("size:>") {
                minSize = Self.parseByteSize(String(lower.dropFirst(6)))
            } else if lower.hasPrefix("size:<") {
                maxSize = Self.parseByteSize(String(lower.dropFirst(6)))
            } else {
                textParts.append(token)
            }
        }

        self.textTerm = textParts.joined(separator: " ")
        self.extensions = exts
        self.minSizeBytes = minSize
        self.maxSizeBytes = maxSize
        self.kindFilter = kind
    }

    public func matches(_ item: FileItem) -> Bool {
        if let kindFilter {
            switch kindFilter {
            case .folder where !item.isFolderContainer: return false
            case .file where item.isFolderContainer: return false
            default: break
            }
        }

        if !extensions.isEmpty {
            let ext = item.fileExtension.lowercased()
            if !extensions.contains(ext) { return false }
        }

        if let minSizeBytes {
            guard let size = item.size, size >= minSizeBytes else { return false }
        }

        if let maxSizeBytes {
            guard let size = item.size, size <= maxSizeBytes else { return false }
        }

        if !textTerm.isEmpty {
            return item.name.localizedCaseInsensitiveContains(textTerm)
        }

        return true
    }

    static func parseByteSize(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespaces).uppercased()
        let multipliers: [(String, Int64)] = [
            ("GB", 1_000_000_000),
            ("G", 1_000_000_000),
            ("MB", 1_000_000),
            ("M", 1_000_000),
            ("KB", 1_000),
            ("K", 1_000),
            ("B", 1)
        ]
        for (suffix, mult) in multipliers where s.hasSuffix(suffix) {
            let numStr = String(s.dropLast(suffix.count))
            if let num = Double(numStr) {
                return Int64(num * Double(mult))
            }
        }
        if let num = Int64(s) {
            return num
        }
        return nil
    }
}

public struct SearchEngine: Sendable {
    private let fs = FileSystemService()

    public init() {}

    public func filter(_ items: [FileItem], query rawQuery: String) -> [FileItem] {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        let query = SearchQuery(raw: trimmed)
        return items.filter { query.matches($0) }
    }

    public func searchRecursively(
        in root: URL,
        query rawQuery: String,
        includeHidden: Bool = false,
        maxResults: Int = 500
    ) async -> [FileItem] {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let query = SearchQuery(raw: trimmed)
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.nameKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey],
            options: options
        ) else {
            return []
        }

        var results: [FileItem] = []
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled || results.count >= maxResults { break }
            if let item = fs.makeFileItem(for: url), query.matches(item) {
                results.append(item)
            }
        }
        return results
    }
}
