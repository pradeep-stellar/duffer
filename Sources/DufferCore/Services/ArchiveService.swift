import Foundation
import UniformTypeIdentifiers

public struct ArchiveService: Sendable {
    public init() {}

    public func isSupportedArchive(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "zip"
    }

    public struct ArchiveEntry: Sendable, Equatable {
        public let path: String
        public let size: Int64
        public let isDirectory: Bool

        public init(path: String, size: Int64, isDirectory: Bool) {
            self.path = path
            self.size = size
            self.isDirectory = isDirectory
        }
    }

    /// Archives the preview pane can list (ZIP via zipinfo, TAR family via tar, which auto-detects compression).
    public static func isPreviewableArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return [".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz"].contains { name.hasSuffix($0) }
    }

    public func entries(in archiveURL: URL) async throws -> [ArchiveEntry] {
        if archiveURL.pathExtension.lowercased() == "zip" {
            let output = try await runProcess("/usr/bin/zipinfo", arguments: ["-l", archiveURL.path])
            return output.split(separator: "\n").compactMap { line in
                guard let parsed = parseZipInfoLine(String(line)) else { return nil }
                return ArchiveEntry(path: parsed.path, size: parsed.size, isDirectory: parsed.path.hasSuffix("/"))
            }
        }
        let output = try await runProcess("/usr/bin/tar", arguments: ["-tvf", archiveURL.path])
        return Self.parseTarVerbose(output)
    }

    /// Parses `tar -tvf` lines: perms, links, owner, group, size, month, day, time/year, name.
    public static func parseTarVerbose(_ output: String) -> [ArchiveEntry] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 9, let kind = parts[0].first, "-dlhc".contains(kind) else { return nil }
            return ArchiveEntry(path: String(parts[8]), size: Int64(parts[4]) ?? 0, isDirectory: kind == "d")
        }
    }

    public func listEntries(in archiveURL: URL, subpath: String = "") async throws -> [FileItem] {
        let output = try await runProcess("/usr/bin/zipinfo", arguments: ["-l", archiveURL.path])
        let normalizedSub = subpath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let prefix = normalizedSub.isEmpty ? "" : normalizedSub + "/"

        var seenDirs: Set<String> = []
        var items: [FileItem] = []

        for line in output.split(separator: "\n") {
            guard let parsed = parseZipInfoLine(String(line)) else { continue }
            var rel = parsed.path
            if !prefix.isEmpty {
                guard rel.hasPrefix(prefix) else { continue }
                rel = String(rel.dropFirst(prefix.count))
            }
            if rel.isEmpty { continue }

            let isDirEntry = rel.hasSuffix("/")
            let trimmedRel = isDirEntry ? String(rel.dropLast()) : rel
            if trimmedRel.isEmpty { continue }

            if let slashIdx = trimmedRel.firstIndex(of: "/") {
                let dirName = String(trimmedRel[..<slashIdx])
                if seenDirs.insert(dirName).inserted {
                    let fullInternal = prefix + dirName
                    let virtualURL = archiveURL.appendingPathComponent(fullInternal)
                    items.append(FileItem(
                        url: virtualURL,
                        name: dirName,
                        isDirectory: true,
                        localizedTypeDescription: "Archive Folder"
                    ))
                }
            } else if isDirEntry {
                if seenDirs.insert(trimmedRel).inserted {
                    let virtualURL = archiveURL.appendingPathComponent(prefix + trimmedRel)
                    items.append(FileItem(
                        url: virtualURL,
                        name: trimmedRel,
                        isDirectory: true,
                        localizedTypeDescription: "Archive Folder"
                    ))
                }
            } else {
                let virtualURL = archiveURL.appendingPathComponent(prefix + trimmedRel)
                let ext = (trimmedRel as NSString).pathExtension
                let ut = ext.isEmpty ? nil : UTType(filenameExtension: ext)
                items.append(FileItem(
                    url: virtualURL,
                    name: trimmedRel,
                    isDirectory: false,
                    size: parsed.size,
                    contentType: ut,
                    localizedTypeDescription: ut?.localizedDescription ?? "Archived File"
                ))
            }
        }

        return FileComparator(column: .name, ascending: true, foldersFirst: true).sort(items)
    }

    public func extractEntry(from archiveURL: URL, entryPath: String) async throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DufferArchivePreview_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        _ = try await runProcess("/usr/bin/unzip", arguments: ["-o", "-q", archiveURL.path, entryPath, "-d", tempDir.path])
        return tempDir.appendingPathComponent(entryPath)
    }

    public func extractAll(archiveURL: URL, to destinationFolder: URL) async throws {
        try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        _ = try await runProcess("/usr/bin/unzip", arguments: ["-o", "-q", archiveURL.path, "-d", destinationFolder.path])
    }

    public func compress(urls: [URL], to archiveURL: URL) async throws {
        guard !urls.isEmpty else { return }
        let parent = urls[0].deletingLastPathComponent()
        let names = urls.map(\.lastPathComponent)
        _ = try await runProcess(
            "/usr/bin/zip",
            arguments: ["-r", "-q", archiveURL.path] + names,
            workingDirectory: parent
        )
    }

    private func parseZipInfoLine(_ line: String) -> (size: Int64, path: String)? {
        // Standard zipinfo -l line:
        // -rw-r--r--  2.0 unx     1234 b- 456 defN 26-Dec-03 21:00 folder/file.txt
        let parts = line.split(maxSplits: 9, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
        guard parts.count >= 10 else { return nil }
        guard parts[0].hasPrefix("-") || parts[0].hasPrefix("d") else { return nil }
        let size = Int64(parts[3]) ?? 0
        let path = String(parts[9])
        return (size, path)
    }

    private func runProcess(_ executable: String, arguments: [String], workingDirectory: URL? = nil) async throws -> String {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            if let workingDirectory {
                process.currentDirectoryURL = workingDirectory
            }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        }.value
    }
}
