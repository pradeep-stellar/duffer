import Foundation

public enum ConflictResolution: String, Sendable {
    case replace
    case skip
    case keepBoth
}

public struct ConflictDecision: Sendable {
    public let resolution: ConflictResolution
    public let applyToAll: Bool

    public init(resolution: ConflictResolution, applyToAll: Bool = false) {
        self.resolution = resolution
        self.applyToAll = applyToAll
    }
}

public struct TransferProgress: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let totalItems: Int
    public let completedItems: Int
    public let currentFileName: String
    public let isCancelled: Bool

    public var fractionCompleted: Double {
        guard totalItems > 0 else { return 0 }
        return Double(completedItems) / Double(totalItems)
    }
}

public enum FileOperationError: Error, LocalizedError, Sendable {
    case destinationExists(URL)
    case invalidName(String)
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .destinationExists(let url):
            return "An item named \"\(url.lastPathComponent)\" already exists."
        case .invalidName(let name):
            return "Invalid file name: \"\(name)\""
        case .operationFailed(let msg):
            return msg
        }
    }
}

public actor FileOperationQueue {
    public typealias ConflictHandler = @Sendable (URL, URL) async -> ConflictDecision
    public typealias ProgressHandler = @Sendable (TransferProgress) async -> Void

    public init() {}

    public func copyItems(
        _ sources: [URL],
        to destinationFolder: URL,
        onProgress: ProgressHandler? = nil,
        onConflict: ConflictHandler? = nil
    ) async throws -> [URL] {
        try await transferItems(
            sources,
            to: destinationFolder,
            isMove: false,
            onProgress: onProgress,
            onConflict: onConflict
        )
    }

    public func moveItems(
        _ sources: [URL],
        to destinationFolder: URL,
        onProgress: ProgressHandler? = nil,
        onConflict: ConflictHandler? = nil
    ) async throws -> [URL] {
        try await transferItems(
            sources,
            to: destinationFolder,
            isMove: true,
            onProgress: onProgress,
            onConflict: onConflict
        )
    }

    private func transferItems(
        _ sources: [URL],
        to destinationFolder: URL,
        isMove: Bool,
        onProgress: ProgressHandler?,
        onConflict: ConflictHandler?
    ) async throws -> [URL] {
        let fm = FileManager.default
        let opId = UUID()
        let title = isMove ? "Moving \(sources.count) item(s)" : "Copying \(sources.count) item(s)"
        var results: [URL] = []
        var stickyDecision: ConflictResolution?

        for (index, source) in sources.enumerated() {
            if Task.isCancelled { break }
            await onProgress?(TransferProgress(
                id: opId,
                title: title,
                totalItems: sources.count,
                completedItems: index,
                currentFileName: source.lastPathComponent,
                isCancelled: false
            ))

            var targetURL = destinationFolder.appendingPathComponent(source.lastPathComponent)

            if source.standardizedFileURL == targetURL.standardizedFileURL {
                if !isMove {
                    targetURL = uniqueDestinationURL(for: targetURL)
                } else {
                    continue
                }
            } else if fm.fileExists(atPath: targetURL.path) {
                let resolution: ConflictResolution
                if let sticky = stickyDecision {
                    resolution = sticky
                } else if let onConflict {
                    let decision = await onConflict(source, targetURL)
                    if decision.applyToAll {
                        stickyDecision = decision.resolution
                    }
                    resolution = decision.resolution
                } else {
                    resolution = .keepBoth
                }

                switch resolution {
                case .skip:
                    continue
                case .replace:
                    try fm.removeItem(at: targetURL)
                case .keepBoth:
                    targetURL = uniqueDestinationURL(for: targetURL)
                }
            }

            if isMove {
                try fm.moveItem(at: source, to: targetURL)
            } else {
                try fm.copyItem(at: source, to: targetURL)
            }
            results.append(targetURL)
        }

        await onProgress?(TransferProgress(
            id: opId,
            title: title,
            totalItems: sources.count,
            completedItems: sources.count,
            currentFileName: "",
            isCancelled: Task.isCancelled
        ))
        return results
    }

    public func renameItem(at url: URL, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw FileOperationError.invalidName(newName)
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        if destination.standardizedFileURL == url.standardizedFileURL {
            return url
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            throw FileOperationError.destinationExists(destination)
        }
        try fm.moveItem(at: url, to: destination)
        return destination
    }

    public func createFolder(named baseName: String = "New Folder", in folder: URL) throws -> URL {
        let fm = FileManager.default
        let target = uniqueDestinationURL(for: folder.appendingPathComponent(baseName))
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        return target
    }

    public func createFile(named baseName: String = "New Text Document.txt", in folder: URL, contents: Data = Data()) throws -> URL {
        let fm = FileManager.default
        let target = uniqueDestinationURL(for: folder.appendingPathComponent(baseName))
        guard fm.createFile(atPath: target.path, contents: contents) else {
            throw FileOperationError.operationFailed("Could not create \(target.lastPathComponent)")
        }
        return target
    }

    public func trashItems(_ urls: [URL]) throws -> [URL] {
        let fm = FileManager.default
        var trashed: [URL] = []
        for url in urls {
            var resultingURL: NSURL?
            try fm.trashItem(at: url, resultingItemURL: &resultingURL)
            if let out = resultingURL as URL? {
                trashed.append(out)
            }
        }
        return trashed
    }

    public func permanentlyDeleteItems(_ urls: [URL]) throws {
        let fm = FileManager.default
        for url in urls {
            try fm.removeItem(at: url)
        }
    }

    public func uniqueDestinationURL(for url: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            return url
        }
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension

        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            let candidate = folder.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}
