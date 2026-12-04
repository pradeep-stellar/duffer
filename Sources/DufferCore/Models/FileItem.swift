import Foundation
import UniformTypeIdentifiers

public enum SortColumn: String, Codable, CaseIterable, Sendable {
    case name
    case dateModified
    case dateCreated
    case type
    case size
}

public enum ViewMode: String, Codable, CaseIterable, Sendable {
    case details
    case list
    case grid
}

public enum GroupByMode: String, Codable, CaseIterable, Sendable {
    case none = "None"
    case type = "Type"
    case dateModified = "Date Modified"
    case firstLetter = "First Letter"
}

public struct FileItem: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let stem: String
    public let fileExtension: String
    public let isDirectory: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    public let isPackage: Bool
    public let size: Int64?
    public let dateModified: Date?
    public let dateCreated: Date?
    public let contentType: UTType?
    public let localizedTypeDescription: String
    public let posixPermissions: Int?

    public init(
        url: URL,
        name: String? = nil,
        isDirectory: Bool,
        isHidden: Bool = false,
        isSymlink: Bool = false,
        isPackage: Bool = false,
        size: Int64? = nil,
        dateModified: Date? = nil,
        dateCreated: Date? = nil,
        contentType: UTType? = nil,
        localizedTypeDescription: String? = nil,
        posixPermissions: Int? = nil
    ) {
        let resolvedName = name ?? url.lastPathComponent
        self.url = url
        self.name = resolvedName
        if isDirectory && !isPackage {
            self.stem = resolvedName
            self.fileExtension = ""
        } else {
            let ext = (resolvedName as NSString).pathExtension
            self.fileExtension = ext
            if ext.isEmpty {
                self.stem = resolvedName
            } else {
                self.stem = (resolvedName as NSString).deletingPathExtension
            }
        }
        self.isDirectory = isDirectory
        self.isHidden = isHidden
        self.isSymlink = isSymlink
        self.isPackage = isPackage
        self.size = size
        self.dateModified = dateModified
        self.dateCreated = dateCreated
        self.contentType = contentType
        self.localizedTypeDescription = localizedTypeDescription ?? (isDirectory ? "Folder" : (contentType?.localizedDescription ?? "Document"))
        self.posixPermissions = posixPermissions
    }

    public var isFolderContainer: Bool {
        isDirectory && !isPackage
    }

    public var formattedPermissions: String {
        guard let mode = posixPermissions else { return "—" }
        let perms = mode & 0o777
        func triplet(_ val: Int) -> String {
            let r = (val & 4) != 0 ? "r" : "-"
            let w = (val & 2) != 0 ? "w" : "-"
            let x = (val & 1) != 0 ? "x" : "-"
            return r + w + x
        }
        return triplet((perms >> 6) & 7) + triplet((perms >> 3) & 7) + triplet(perms & 7)
    }
}

public struct FileComparator: Sendable {
    public let column: SortColumn
    public let ascending: Bool
    public let foldersFirst: Bool

    public init(column: SortColumn = .name, ascending: Bool = true, foldersFirst: Bool = true) {
        self.column = column
        self.ascending = ascending
        self.foldersFirst = foldersFirst
    }

    public func areInIncreasingOrder(_ lhs: FileItem, _ rhs: FileItem) -> Bool {
        if foldersFirst && lhs.isFolderContainer != rhs.isFolderContainer {
            return lhs.isFolderContainer
        }

        let result: ComparisonResult
        switch column {
        case .name:
            result = lhs.name.localizedStandardCompare(rhs.name)
        case .dateModified:
            let lDate = lhs.dateModified ?? .distantPast
            let rDate = rhs.dateModified ?? .distantPast
            result = lDate.compare(rDate)
        case .dateCreated:
            let lDate = lhs.dateCreated ?? .distantPast
            let rDate = rhs.dateCreated ?? .distantPast
            result = lDate.compare(rDate)
        case .type:
            let typeCmp = lhs.localizedTypeDescription.localizedStandardCompare(rhs.localizedTypeDescription)
            result = typeCmp == .orderedSame ? lhs.name.localizedStandardCompare(rhs.name) : typeCmp
        case .size:
            let lSize = lhs.size ?? -1
            let rSize = rhs.size ?? -1
            if lSize == rSize {
                result = lhs.name.localizedStandardCompare(rhs.name)
            } else {
                result = lSize < rSize ? .orderedAscending : .orderedDescending
            }
        }

        if result == .orderedSame {
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return ascending ? (result == .orderedAscending) : (result == .orderedDescending)
    }

    public func sort(_ items: [FileItem]) -> [FileItem] {
        items.sorted(by: areInIncreasingOrder)
    }
}

public struct BreadcrumbSegment: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let title: String
    public let url: URL
}

public enum PathUtils {
    public static func resolveUserPath(_ raw: String, relativeTo base: URL? = nil) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let expanded: String
        if trimmed == "~" || trimmed.hasPrefix("~/") {
            expanded = (trimmed as NSString).expandingTildeInPath
        } else if trimmed.hasPrefix("/") {
            expanded = trimmed
        } else if let base {
            expanded = base.appendingPathComponent(trimmed).path
        } else {
            expanded = trimmed
        }

        let standardized = (expanded as NSString).standardizingPath
        return URL(fileURLWithPath: standardized)
    }

    public static func breadcrumbs(for url: URL) -> [BreadcrumbSegment] {
        let standardized = url.standardizedFileURL
        let components = standardized.pathComponents
        guard !components.isEmpty else { return [] }

        var segments: [BreadcrumbSegment] = []
        var current = URL(fileURLWithPath: "/")
        for (idx, comp) in components.enumerated() {
            if idx == 0 && comp == "/" {
                segments.append(BreadcrumbSegment(title: "Macintosh HD", url: current))
            } else if comp != "/" {
                current = current.appendingPathComponent(comp, isDirectory: true)
                segments.append(BreadcrumbSegment(title: comp, url: current))
            }
        }
        return segments
    }
}
