import Foundation
import UniformTypeIdentifiers

public struct VolumeInfo: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isEjectable: Bool
    public let isRemovable: Bool
    public let totalCapacity: Int64?
    public let availableCapacity: Int64?
}

public enum FileSystemError: Error, LocalizedError, Sendable {
    case directoryNotFound(URL)
    case notADirectory(URL)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let url):
            return "Folder not found: \(url.path)"
        case .notADirectory(let url):
            return "Not a folder: \(url.path)"
        }
    }
}

public final class DirectoryWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: Int32 = -1
    private let queue = DispatchQueue(label: "com.duffer.dirwatcher", qos: .utility)

    public init() {}

    public func watch(url: URL, onChange: @escaping @Sendable () -> Void) {
        stop()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        self.fileDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .attrib, .extend],
            queue: queue
        )
        src.setEventHandler(handler: onChange)
        src.setCancelHandler { [fd] in
            close(fd)
        }
        self.source = src
        src.resume()
    }

    public func stop() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }

    deinit {
        stop()
    }
}

public struct FileSystemService: Sendable {
    private static let resourceKeys: Set<URLResourceKey> = [
        .nameKey,
        .isDirectoryKey,
        .isHiddenKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .fileSizeKey,
        .totalFileSizeKey,
        .contentModificationDateKey,
        .creationDateKey,
        .contentTypeKey,
        .localizedTypeDescriptionKey
    ]

    public init() {}

    public func listDirectory(
        at url: URL,
        includeHidden: Bool = false,
        comparator: FileComparator = FileComparator()
    ) async throws -> [FileItem] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw FileSystemError.directoryNotFound(url)
        }
        guard isDir.boolValue else {
            throw FileSystemError.notADirectory(url)
        }

        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let urls = try fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Array(Self.resourceKeys),
            options: options
        )

        let items: [FileItem] = urls.compactMap { itemURL in
            makeFileItem(for: itemURL)
        }
        return comparator.sort(items)
    }

    public func listSubdirectories(at url: URL, includeHidden: Bool = false) -> [FileItem] {
        let fm = FileManager.default
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        guard let urls = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey, .nameKey],
            options: options
        ) else {
            return []
        }

        let dirs = urls.compactMap { itemURL -> FileItem? in
            guard let item = makeFileItem(for: itemURL), item.isFolderContainer else {
                return nil
            }
            return item
        }
        return FileComparator(column: .name, ascending: true, foldersFirst: true).sort(dirs)
    }

    public func makeFileItem(for url: URL) -> FileItem? {
        let values = try? url.resourceValues(forKeys: Self.resourceKeys)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let isDirectory = values?.isDirectory ?? ((attrs?[.type] as? FileAttributeType) == .typeDirectory)
        let isPackage = values?.isPackage ?? false
        let isHidden = values?.isHidden ?? url.lastPathComponent.hasPrefix(".")
        let isSymlink = values?.isSymbolicLink ?? false
        let size: Int64? = {
            if isDirectory && !isPackage { return nil }
            if let s = values?.fileSize { return Int64(s) }
            if let s = attrs?[.size] as? NSNumber { return s.int64Value }
            return nil
        }()
        let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue

        return FileItem(
            url: url,
            name: values?.name ?? url.lastPathComponent,
            isDirectory: isDirectory,
            isHidden: isHidden,
            isSymlink: isSymlink,
            isPackage: isPackage,
            size: size,
            dateModified: values?.contentModificationDate ?? (attrs?[.modificationDate] as? Date),
            dateCreated: values?.creationDate ?? (attrs?[.creationDate] as? Date),
            contentType: values?.contentType,
            localizedTypeDescription: values?.localizedTypeDescription,
            posixPermissions: perms
        )
    }

    public func calculateFolderSize(at url: URL) async -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: []
        ) else {
            return 0
        }

        var total: Int64 = 0
        while let obj = enumerator.nextObject() as? URL {
            if Task.isCancelled { break }
            if let values = try? obj.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func mountedVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let name = values?.volumeName ?? url.lastPathComponent
            return VolumeInfo(
                url: url,
                name: name,
                isEjectable: values?.volumeIsEjectable ?? false,
                isRemovable: values?.volumeIsRemovable ?? false,
                totalCapacity: values?.volumeTotalCapacity.map(Int64.init),
                availableCapacity: values?.volumeAvailableCapacityForImportantUsage
            )
        }
    }

    public func availableDiskSpace(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage {
            return important
        }
        if let standard = values?.volumeAvailableCapacity {
            return Int64(standard)
        }
        return nil
    }
}
