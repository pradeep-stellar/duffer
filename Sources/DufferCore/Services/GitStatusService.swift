import Foundation

public enum GitFileStatus: String, Sendable {
    case modified = "M"
    case added = "A"
    case deleted = "D"
    case renamed = "R"
    case untracked = "?"
    case conflict = "!"
}

public struct GitRepoSnapshot: Sendable {
    public let rootURL: URL
    public let branch: String
    public let fileStatuses: [URL: GitFileStatus]

    public init(rootURL: URL, branch: String, fileStatuses: [URL: GitFileStatus]) {
        self.rootURL = rootURL
        self.branch = branch
        self.fileStatuses = fileStatuses
    }
}

public struct GitStatusService: Sendable {
    public init() {}

    public func fetchStatus(for directory: URL) async -> GitRepoSnapshot? {
        guard let rootPath = await runGit(["rev-parse", "--show-toplevel"], in: directory)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rootPath.isEmpty else {
            return nil
        }

        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        let branch = (await runGit(["rev-parse", "--abbrev-ref", "HEAD"], in: rootURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines)) ?? "HEAD"

        let porcelain = await runGit(["status", "--porcelain=v1", "-z"], in: rootURL) ?? ""
        let statuses = Self.parsePorcelain(porcelain, repoRoot: rootURL)
        return GitRepoSnapshot(rootURL: rootURL, branch: branch, fileStatuses: statuses)
    }

    public static func parsePorcelain(_ output: String, repoRoot: URL) -> [URL: GitFileStatus] {
        var result: [URL: GitFileStatus] = [:]
        let entries = output.split(separator: "\0", omittingEmptySubsequences: true)
        var i = 0
        while i < entries.count {
            let entry = String(entries[i])
            guard entry.count >= 4 else {
                i += 1
                continue
            }
            let code = String(entry.prefix(2))
            let relPath = String(entry.dropFirst(3))
            let fullURL = repoRoot.appendingPathComponent(relPath).standardizedFileURL

            let status: GitFileStatus
            if code == "??" {
                status = .untracked
            } else if code.contains("U") || code == "AA" || code == "DD" {
                status = .conflict
            } else if code.contains("A") {
                status = .added
            } else if code.contains("D") {
                status = .deleted
            } else if code.contains("R") {
                status = .renamed
                i += 1 // skip original path in -z output
            } else {
                status = .modified
            }

            result[fullURL] = status
            i += 1
        }
        return result
    }

    private func runGit(_ args: [String], in directory: URL) async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = args
            process.currentDirectoryURL = directory
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return nil }
                return String(data: data, encoding: .utf8)
            } catch {
                return nil
            }
        }.value
    }
}
