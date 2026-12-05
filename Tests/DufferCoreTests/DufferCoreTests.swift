import DufferCore
import Foundation
import Testing

private struct MockPasteboard: PasteboardProvider, @unchecked Sendable {
    final class Box: @unchecked Sendable {
        var urls: [URL] = []
        var text: String = ""
    }
    let box = Box()

    func writeFileURLs(_ urls: [URL]) { box.urls = urls }
    func readFileURLs() -> [URL] { box.urls }
    func writeString(_ string: String) { box.text = string }
}

@Suite("DufferCore Tests")
struct DufferCoreTests {

    @Test("Folders-first and natural numeric sorting")
    func foldersFirstAndNaturalSort() {
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/file10.txt"), isDirectory: false, size: 100),
            FileItem(url: URL(fileURLWithPath: "/tmp/file2.txt"), isDirectory: false, size: 200),
            FileItem(url: URL(fileURLWithPath: "/tmp/zeta"), isDirectory: true),
            FileItem(url: URL(fileURLWithPath: "/tmp/alpha"), isDirectory: true)
        ]

        let sorted = FileComparator(column: .name, ascending: true, foldersFirst: true).sort(items)
        #expect(sorted.map(\.name) == ["alpha", "zeta", "file2.txt", "file10.txt"])

        let sortedDesc = FileComparator(column: .name, ascending: false, foldersFirst: true).sort(items)
        #expect(sortedDesc.map(\.name) == ["zeta", "alpha", "file10.txt", "file2.txt"])
    }

    @Test("Path resolution (~, ..) and breadcrumbs")
    func pathResolutionAndBreadcrumbs() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(PathUtils.resolveUserPath("~/Documents")?.path == "\(home)/Documents")
        #expect(
            PathUtils.resolveUserPath("../sub", relativeTo: URL(fileURLWithPath: "/Users/test/dir"))?.path == "/Users/test/sub"
        )

        let crumbs = PathUtils.breadcrumbs(for: URL(fileURLWithPath: "/Users/test/projects"))
        #expect(crumbs.map(\.title) == ["Macintosh HD", "Users", "test", "projects"])
    }

    @Test("Clipboard Cut vs Copy state")
    @MainActor
    func clipboardCutAndCopyState() {
        let mockPB = MockPasteboard()
        let clipboard = ClipboardManager(pasteboard: mockPB)
        let u1 = URL(fileURLWithPath: "/tmp/a.txt")
        let u2 = URL(fileURLWithPath: "/tmp/b.txt")

        clipboard.cut([u1, u2])
        #expect(clipboard.isCut(u1))
        #expect(clipboard.isCut(u2))
        #expect(clipboard.itemsForPaste().isCut == true)

        clipboard.clearCutState()
        #expect(!clipboard.isCut(u1))

        clipboard.copy([u1])
        #expect(!clipboard.isCut(u1))
        #expect(clipboard.itemsForPaste().isCut == false)
    }

    @Test("FileOperationQueue copy, conflict resolution, and rename")
    func fileOperationsAndConflictResolution() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("DufferTests_\(UUID().uuidString)")
        let srcDir = tempRoot.appendingPathComponent("src")
        let dstDir = tempRoot.appendingPathComponent("dst")
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let queue = FileOperationQueue()
        let createdFile = try await queue.createFile(named: "notes.txt", in: srcDir, contents: Data("hello".utf8))
        #expect(fm.fileExists(atPath: createdFile.path))

        let copied = try await queue.copyItems([createdFile], to: dstDir)
        #expect(copied.count == 1)
        #expect(fm.fileExists(atPath: dstDir.appendingPathComponent("notes.txt").path))

        let copiedAgain = try await queue.copyItems([createdFile], to: dstDir, onConflict: { _, _ in
            ConflictDecision(resolution: .keepBoth)
        })
        #expect(copiedAgain.first?.lastPathComponent == "notes 2.txt")

        let renamed = try await queue.renameItem(at: copiedAgain[0], to: "renamed.txt")
        #expect(renamed.lastPathComponent == "renamed.txt")
        #expect(fm.fileExists(atPath: renamed.path))
    }

    @Test("BatchRenameEngine regex, numbering, and conflict detection")
    func batchRenameRegexNumberingAndConflicts() {
        let engine = BatchRenameEngine()
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/IMG_001.jpg"), isDirectory: false),
            FileItem(url: URL(fileURLWithPath: "/tmp/IMG_002.jpg"), isDirectory: false)
        ]

        let rule = BatchRenameRule(
            findText: "IMG_\\d+",
            replaceText: "vacation",
            useRegex: true,
            includeNumbering: true,
            startNumber: 1,
            numberPadding: 2,
            numberSeparator: "-"
        )

        let preview = engine.preview(items: items, rule: rule)
        #expect(preview.map(\.newName) == ["vacation-01.jpg", "vacation-02.jpg"])
        #expect(!preview.contains { $0.hasConflict })

        let conflictRule = BatchRenameRule(findText: "IMG_\\d+", replaceText: "same", useRegex: true)
        let conflictPreview = engine.preview(items: items, rule: conflictRule)
        #expect(conflictPreview.allSatisfy { $0.hasConflict })
    }

    @Test("SearchEngine operators (ext:, size:>, kind:)")
    func searchQueryOperators() {
        let engine = SearchEngine()
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/App.swift"), isDirectory: false, size: 5_000),
            FileItem(url: URL(fileURLWithPath: "/tmp/Video.mp4"), isDirectory: false, size: 5_000_000),
            FileItem(url: URL(fileURLWithPath: "/tmp/Sources"), isDirectory: true)
        ]

        #expect(engine.filter(items, query: "ext:swift").map(\.name) == ["App.swift"])
        #expect(engine.filter(items, query: "size:>1MB").map(\.name) == ["Video.mp4"])
        #expect(engine.filter(items, query: "kind:folder").map(\.name) == ["Sources"])
        #expect(engine.filter(items, query: "app").map(\.name) == ["App.swift"])
    }

    @Test("UndoHistoryManager undo and redo rename")
    @MainActor
    func undoRedoRename() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("DufferUndo_\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let oldURL = tempRoot.appendingPathComponent("before.txt")
        let newURL = tempRoot.appendingPathComponent("after.txt")
        fm.createFile(atPath: oldURL.path, contents: Data("abc".utf8))
        try fm.moveItem(at: oldURL, to: newURL)

        let manager = UndoHistoryManager()
        manager.record(.rename(oldURL: oldURL, newURL: newURL))
        #expect(manager.canUndo)

        try manager.undo()
        #expect(fm.fileExists(atPath: oldURL.path))
        #expect(!fm.fileExists(atPath: newURL.path))
        #expect(manager.canRedo)

        try manager.redo()
        #expect(fm.fileExists(atPath: newURL.path))
        #expect(!fm.fileExists(atPath: oldURL.path))
    }

    @Test("ArchiveService compress, list, and extract ZIP")
    func archiveCompressListExtract() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("DufferZip_\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let sample = tempRoot.appendingPathComponent("hello.txt")
        fm.createFile(atPath: sample.path, contents: Data("zip-content".utf8))

        let zipURL = tempRoot.appendingPathComponent("test.zip")
        let service = ArchiveService()
        try await service.compress(urls: [sample], to: zipURL)
        #expect(fm.fileExists(atPath: zipURL.path))

        let entries = try await service.listEntries(in: zipURL)
        #expect(entries.contains { $0.name == "hello.txt" })

        let extractDir = tempRoot.appendingPathComponent("out")
        try await service.extractAll(archiveURL: zipURL, to: extractDir)
        #expect(fm.fileExists(atPath: extractDir.appendingPathComponent("hello.txt").path))
    }

    @Test("GitStatusService porcelain parser")
    func gitPorcelainParser() {
        let root = URL(fileURLWithPath: "/tmp/repo")
        let raw = " M Sources/App.swift\0A  README.md\0?? new.txt\0"
        let map = GitStatusService.parsePorcelain(raw, repoRoot: root)
        #expect(map[root.appendingPathComponent("Sources/App.swift").standardizedFileURL] == .modified)
        #expect(map[root.appendingPathComponent("README.md").standardizedFileURL] == .added)
        #expect(map[root.appendingPathComponent("new.txt").standardizedFileURL] == .untracked)
    }

    @Test("FolderCompareService classification")
    func folderCompare() {
        let now = Date()
        let left = [
            FileItem(url: URL(fileURLWithPath: "/L/same.txt"), isDirectory: false, size: 10, dateModified: now),
            FileItem(url: URL(fileURLWithPath: "/L/onlyL.txt"), isDirectory: false, size: 10, dateModified: now),
            FileItem(url: URL(fileURLWithPath: "/L/updated.txt"), isDirectory: false, size: 10, dateModified: now.addingTimeInterval(60))
        ]
        let right = [
            FileItem(url: URL(fileURLWithPath: "/R/same.txt"), isDirectory: false, size: 10, dateModified: now),
            FileItem(url: URL(fileURLWithPath: "/R/updated.txt"), isDirectory: false, size: 10, dateModified: now)
        ]

        let res = FolderCompareService().compare(left: left, right: right)
        #expect(res.left[URL(fileURLWithPath: "/L/same.txt")] == .identical)
        #expect(res.left[URL(fileURLWithPath: "/L/onlyL.txt")] == .onlyHere)
        #expect(res.left[URL(fileURLWithPath: "/L/updated.txt")] == .newer)
        #expect(res.right[URL(fileURLWithPath: "/R/updated.txt")] == .older)
    }

    @Test("MarkdownHTML renders blocks and neutralises unsafe input")
    func markdownHTML() {
        let md = "# Title\n\nhi **b** *i* `<c>` [ok](https://a.b) [bad](javascript:alert(1))\n\n- a\n  - nested\n1. n\n\n| h1 | h2 |\n|---|---|\n| x | y |\n\n<script>x</script>\n\n```\nlet x = 1 < 2\n```\n"
        let html = MarkdownHTML.body(md)
        #expect(html.contains("<h1>Title</h1>"))
        #expect(html.contains("<strong>b</strong>") && html.contains("<em>i</em>"))
        #expect(html.contains("<code>&lt;c&gt;</code>"))
        #expect(html.contains("<a href=\"https://a.b\">ok</a>"))
        #expect(!html.contains("javascript:") && !html.contains("<script>"))
        #expect(html.contains("<ul><li>a</li><ul><li>nested</li></ul></ul><ol><li>n</li></ol>"))
        #expect(html.contains("<th>h1</th>") && html.contains("<td>y</td>"))
        #expect(html.contains("<pre><code>let x = 1 &lt; 2</code></pre>"))
    }

    @Test("DelimitedText handles quotes, embedded delimiters and CRLF")
    func delimitedText() {
        #expect(DelimitedText.parse("a,\"b,c\"\r\n1,\"say \"\"hi\"\"\"\n") == [["a", "b,c"], ["1", "say \"hi\""]])
        #expect(DelimitedText.parse("x\ty", delimiter: "\t") == [["x", "y"]])
    }

    @Test("HexDump formats offsets, hex and printable ASCII")
    func hexDump() {
        let out = HexDump.format(Data("Hi\n".utf8))
        #expect(out.hasPrefix("00000000  48 69 0A"))
        #expect(out.hasSuffix("Hi."))
    }

    @Test("SyntaxHighlighter colours keywords, strings, comments and numbers")
    func syntaxHighlighter() {
        let src = "let x = \"a\" // c\n42"
        let ns = src as NSString
        let tokens = SyntaxHighlighter.tokens(in: src, family: .clike)
        #expect(tokens.map { "\($0.kind):\(ns.substring(with: $0.range))" } == ["keyword:let", "string:\"a\"", "comment:// c", "number:42"])
    }

    @Test("ArchiveService parses tar -tvf listings")
    func tarListing() {
        let out = "-rw-r--r--  0 me staff  3 Dec  4 08:42 hello.txt\ndrwxr-xr-x  0 me staff  0 Dec  4 08:42 d/\n"
        let entries = ArchiveService.parseTarVerbose(out)
        #expect(entries == [
            ArchiveService.ArchiveEntry(path: "hello.txt", size: 3, isDirectory: false),
            ArchiveService.ArchiveEntry(path: "d/", size: 0, isDirectory: true)
        ])
    }
}
