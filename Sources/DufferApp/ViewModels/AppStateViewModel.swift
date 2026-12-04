import AppKit
import Combine
import DufferCore
import Foundation
import SwiftUI

public enum ActivePaneSide: Sendable {
    case left
    case right
}

public struct ConflictPromptState: Identifiable, Sendable {
    public let id = UUID()
    public let sourceURL: URL
    public let destinationURL: URL
    private let continuation: CheckedContinuation<ConflictDecision, Never>

    init(sourceURL: URL, destinationURL: URL, continuation: CheckedContinuation<ConflictDecision, Never>) {
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.continuation = continuation
    }

    public func resolve(_ decision: ConflictDecision) {
        continuation.resume(returning: decision)
    }
}

@MainActor
public final class AppStateViewModel: ObservableObject {
    @Published public var leftPane: PaneViewModel
    @Published public var rightPane: PaneViewModel
    @Published public var activeSide: ActivePaneSide = .left
    @Published public var dualPaneEnabled: Bool
    @Published public var showPreviewPane: Bool
    @Published public var showTerminalDrawer: Bool = false
    @Published public var showCommandPalette: Bool = false
    @Published public var showBatchRenameSheet: Bool = false
    @Published public var propertiesItem: FileItem?
    @Published public var isCompareMode: Bool = false
    @Published public var activeTransfer: TransferProgress?
    @Published public var activeConflict: ConflictPromptState?
    @Published public var addressBarEditTrigger: UUID = UUID()
    @Published public var searchFocusTrigger: UUID = UUID()
    @Published public var volumes: [VolumeInfo] = []
    @Published public var alertError: String?

    public let preferencesStore: PreferencesStore
    public let clipboard: ClipboardManager
    public let undoHistory = UndoHistoryManager()
    public let operationQueue = FileOperationQueue()
    private let archiveService = ArchiveService()
    private let compareService = FolderCompareService()
    private let fs = FileSystemService()
    private var cancellables: Set<AnyCancellable> = []

    public var activePane: PaneViewModel {
        activeSide == .left ? leftPane : rightPane
    }

    public var inactivePane: PaneViewModel {
        activeSide == .left ? rightPane : leftPane
    }

    public init(
        preferencesStore: PreferencesStore = PreferencesStore(),
        clipboard: ClipboardManager = ClipboardManager()
    ) {
        self.preferencesStore = preferencesStore
        self.clipboard = clipboard

        let prefs = preferencesStore.preferences
        let session = preferencesStore.loadSession()

        let home = FileManager.default.homeDirectoryForCurrentUser
        let leftInitial = session?.leftPaneTabs.first.map { URL(fileURLWithPath: $0) } ?? home
        let rightInitial = session?.rightPaneTabs.first.map { URL(fileURLWithPath: $0) } ?? home

        self.leftPane = PaneViewModel(initialURL: leftInitial, viewMode: prefs.defaultViewMode)
        self.rightPane = PaneViewModel(initialURL: rightInitial, viewMode: prefs.defaultViewMode)
        self.dualPaneEnabled = session?.dualPaneEnabled ?? prefs.dualPaneEnabled
        self.showPreviewPane = prefs.showPreviewPane

        if let session, session.leftPaneTabs.count > 1 {
            for path in session.leftPaneTabs.dropFirst() {
                leftPane.openNewTab(at: URL(fileURLWithPath: path))
            }
            leftPane.selectTab(at: session.leftActiveTabIndex)
        }

        syncPreferencesToPanes()
        wireFolderPreferenceCallbacks()
        refreshVolumes()

        preferencesStore.$preferences
            .sink { [weak self] _ in
                self?.syncPreferencesToPanes()
            }
            .store(in: &cancellables)
    }

    public func syncPreferencesToPanes() {
        let prefs = preferencesStore.preferences
        for pane in [leftPane, rightPane] {
            pane.foldersFirst = prefs.foldersFirst
            pane.showHiddenFiles = prefs.showHiddenFiles
        }
    }

    private func wireFolderPreferenceCallbacks() {
        for pane in [leftPane, rightPane] {
            pane.onLookupFolderPreference = { [weak self] url in
                self?.preferencesStore.preferences.folderPreferences[url.standardizedFileURL.path]
            }
            pane.onSaveFolderPreference = { [weak self] url, pref in
                self?.preferencesStore.preferences.folderPreferences[url.standardizedFileURL.path] = pref
            }
        }
    }

    public func refreshVolumes() {
        volumes = fs.mountedVolumes()
    }

    public func saveSession() {
        let session = SessionState(
            leftPaneTabs: leftPane.tabs.map(\.currentURL.path),
            leftActiveTabIndex: leftPane.activeTabIndex,
            rightPaneTabs: rightPane.tabs.map(\.currentURL.path),
            rightActiveTabIndex: rightPane.activeTabIndex,
            dualPaneEnabled: dualPaneEnabled
        )
        preferencesStore.saveSession(session)
    }

    // MARK: - Actions

    public func openItem(_ item: FileItem, in pane: PaneViewModel? = nil) {
        let targetPane = pane ?? activePane
        if let arch = targetPane.activeTab.archiveLocation {
            let prefix = arch.internalPath.isEmpty ? "" : arch.internalPath + "/"
            let entryPath = prefix + item.name
            if item.isFolderContainer {
                targetPane.enterArchive(archiveURL: arch.archiveURL, internalPath: entryPath)
            } else {
                Task {
                    if let extracted = try? await archiveService.extractEntry(from: arch.archiveURL, entryPath: entryPath) {
                        NSWorkspace.shared.open(extracted)
                    }
                }
            }
            return
        }

        if item.isFolderContainer {
            targetPane.navigate(to: item.url)
        } else if archiveService.isSupportedArchive(item.url) {
            targetPane.enterArchive(archiveURL: item.url)
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    public func openSelection() {
        for item in activePane.selectedItems {
            if item.isFolderContainer || archiveService.isSupportedArchive(item.url) || activePane.isInsideArchive {
                openItem(item, in: activePane)
                break
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    public func copySelection() {
        let urls = activePane.selectedItems.map(\.url)
        clipboard.copy(urls)
    }

    public func cutSelection() {
        let urls = activePane.selectedItems.map(\.url)
        clipboard.cut(urls)
    }

    public func pasteIntoActivePane() {
        let (urls, isCut) = clipboard.itemsForPaste()
        guard !urls.isEmpty else { return }
        let dest = activePane.currentURL

        Task { [weak self] in
            guard let self else { return }
            do {
                let handler: FileOperationQueue.ConflictHandler = { [weak self] src, dst in
                    await self?.promptConflict(source: src, destination: dst) ?? ConflictDecision(resolution: .keepBoth)
                }
                let progressHandler: FileOperationQueue.ProgressHandler = { [weak self] prog in
                    await MainActor.run {
                        self?.activeTransfer = prog.completedItems >= prog.totalItems ? nil : prog
                    }
                }

                if isCut {
                    let moved = try await operationQueue.moveItems(urls, to: dest, onProgress: progressHandler, onConflict: handler)
                    if moved.count == urls.count {
                        undoHistory.record(.move(moves: Array(zip(urls, moved))))
                    }
                    clipboard.clearCutState()
                } else {
                    _ = try await operationQueue.copyItems(urls, to: dest, onProgress: progressHandler, onConflict: handler)
                }
                activePane.reload()
                if dualPaneEnabled { inactivePane.reload() }
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    private func promptConflict(source: URL, destination: URL) async -> ConflictDecision {
        await withCheckedContinuation { continuation in
            self.activeConflict = ConflictPromptState(
                sourceURL: source,
                destinationURL: destination,
                continuation: continuation
            )
        }
    }

    public func trashSelection() {
        let urls = activePane.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        Task {
            do {
                let trashed = try await operationQueue.trashItems(urls)
                if trashed.count == urls.count {
                    undoHistory.record(.trash(items: Array(zip(urls, trashed))))
                }
                activePane.selectedURLs.removeAll()
                activePane.reload()
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func permanentlyDeleteSelection() {
        let urls = activePane.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Permanently Delete \(urls.count) Item(s)?"
        alert.informativeText = "This cannot be undone. Items will bypass the Trash."
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Delete Permanently")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            Task {
                do {
                    try await operationQueue.permanentlyDeleteItems(urls)
                    activePane.selectedURLs.removeAll()
                    activePane.reload()
                } catch {
                    alertError = error.localizedDescription
                }
            }
        }
    }

    public func createNewFolder() {
        let dest = activePane.currentURL
        Task {
            do {
                let created = try await operationQueue.createFolder(in: dest)
                undoHistory.record(.create(urls: [created]))
                activePane.reload()
                activePane.selectedURLs = [created]
                activePane.renamingURL = created
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func createNewFile(named name: String = "New Text Document.txt") {
        let dest = activePane.currentURL
        Task {
            do {
                let created = try await operationQueue.createFile(named: name, in: dest)
                undoHistory.record(.create(urls: [created]))
                activePane.reload()
                activePane.selectedURLs = [created]
                activePane.renamingURL = created
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func renameItem(at url: URL, to newName: String) {
        Task {
            do {
                let updated = try await operationQueue.renameItem(at: url, to: newName)
                undoHistory.record(.rename(oldURL: url, newURL: updated))
                activePane.renamingURL = nil
                activePane.reload()
                activePane.selectedURLs = [updated]
            } catch {
                alertError = error.localizedDescription
                activePane.renamingURL = nil
            }
        }
    }

    public func performUndo() {
        do {
            try undoHistory.undo()
            leftPane.reload()
            if dualPaneEnabled { rightPane.reload() }
        } catch {
            alertError = error.localizedDescription
        }
    }

    public func performRedo() {
        do {
            try undoHistory.redo()
            leftPane.reload()
            if dualPaneEnabled { rightPane.reload() }
        } catch {
            alertError = error.localizedDescription
        }
    }

    public func showPropertiesForSelection() {
        if let first = activePane.selectedItems.first {
            propertiesItem = first
        } else if let current = fs.makeFileItem(for: activePane.currentURL) {
            propertiesItem = current
        }
    }

    public func compressSelection() {
        let items = activePane.selectedItems
        guard !items.isEmpty else { return }
        let urls = items.map(\.url)
        let baseName = items.count == 1 ? "\(items[0].stem).zip" : "Archive.zip"
        let dest = activePane.currentURL.appendingPathComponent(baseName)
        Task {
            do {
                let uniqueDest = await operationQueue.uniqueDestinationURL(for: dest)
                try await archiveService.compress(urls: urls, to: uniqueDest)
                activePane.reload()
                activePane.selectedURLs = [uniqueDest]
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func extractSelection() {
        guard let first = activePane.selectedItems.first, archiveService.isSupportedArchive(first.url) else { return }
        let destFolder = activePane.currentURL.appendingPathComponent(first.stem, isDirectory: true)
        Task {
            do {
                try await archiveService.extractAll(archiveURL: first.url, to: destFolder)
                activePane.reload()
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func copySelectionToOtherPane() {
        guard dualPaneEnabled else { return }
        let urls = activePane.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        let dest = inactivePane.currentURL
        Task {
            do {
                _ = try await operationQueue.copyItems(urls, to: dest)
                inactivePane.reload()
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func moveSelectionToOtherPane() {
        guard dualPaneEnabled else { return }
        let urls = activePane.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        let dest = inactivePane.currentURL
        Task {
            do {
                let moved = try await operationQueue.moveItems(urls, to: dest)
                if moved.count == urls.count {
                    undoHistory.record(.move(moves: Array(zip(urls, moved))))
                }
                activePane.reload()
                inactivePane.reload()
            } catch {
                alertError = error.localizedDescription
            }
        }
    }

    public func toggleCompareFolders() {
        if !dualPaneEnabled {
            dualPaneEnabled = true
        }
        isCompareMode.toggle()
        if isCompareMode {
            let result = compareService.compare(left: leftPane.displayedItems, right: rightPane.displayedItems)
            leftPane.compareHighlights = result.left
            rightPane.compareHighlights = result.right
        } else {
            leftPane.compareHighlights.removeAll()
            rightPane.compareHighlights.removeAll()
        }
    }

    public func copySelectedPaths(quoted: Bool = false) {
        let urls = activePane.selectedItems.map(\.url)
        clipboard.copyPaths(urls.isEmpty ? [activePane.currentURL] : urls, quoted: quoted)
    }

    public func openInExternalTerminal(url: URL? = nil) {
        let target = url ?? activePane.currentURL
        let appName = preferencesStore.preferences.externalTerminalApp
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", appName, target.path]
        try? process.run()
    }

    public func openInExternalEditor(url: URL? = nil) {
        let target = url ?? activePane.selectedItems.first?.url ?? activePane.currentURL
        let cmd = preferencesStore.preferences.externalEditorCommand
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [cmd, target.path]
        try? process.run()
    }

    public func toggleDualPane() {
        dualPaneEnabled.toggle()
        saveSession()
    }

    public func togglePreviewPane() {
        showPreviewPane.toggle()
    }

    public func toggleHiddenFiles() {
        preferencesStore.preferences.showHiddenFiles.toggle()
    }

    public func toggleFoldersFirst() {
        preferencesStore.preferences.foldersFirst.toggle()
    }

    public func handleBackspace() {
        switch preferencesStore.preferences.backspaceBehavior {
        case .goUp:
            activePane.goUp()
        case .goBack:
            activePane.goBack()
        }
    }
}
