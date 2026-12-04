import DufferCore
import Foundation
import SwiftUI

public struct ArchiveLocation: Equatable, Sendable {
    public let archiveURL: URL
    public let internalPath: String
}

public struct TabState: Identifiable, Sendable {
    public let id: UUID
    public var currentURL: URL
    public var archiveLocation: ArchiveLocation?
    public var title: String {
        if let arch = archiveLocation {
            if arch.internalPath.isEmpty {
                return arch.archiveURL.lastPathComponent
            }
            return (arch.internalPath as NSString).lastPathComponent
        }
        let name = currentURL.lastPathComponent
        return name.isEmpty ? "Macintosh HD" : name
    }
    public var backStack: [URL] = []
    public var forwardStack: [URL] = []
    public var sortColumn: SortColumn = .name
    public var sortAscending: Bool = true
    public var viewMode: ViewMode = .details
    public var groupBy: GroupByMode = .none
    public var isPinned: Bool = false

    public init(id: UUID = UUID(), currentURL: URL, viewMode: ViewMode = .details) {
        self.id = id
        self.currentURL = currentURL
        self.viewMode = viewMode
    }
}

@MainActor
public final class PaneViewModel: ObservableObject, Identifiable {
    public let id: UUID
    @Published public var tabs: [TabState]
    @Published public var activeTabIndex: Int = 0
    @Published public var items: [FileItem] = []
    @Published public var displayedItems: [FileItem] = []
    @Published public var selectedURLs: Set<URL> = []
    @Published public var filterQuery: String = "" {
        didSet { applyFilterAndSort() }
    }
    @Published public var isRecursiveSearch: Bool = false
    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String?
    @Published public var renamingURL: URL?
    @Published public var folderSizes: [URL: Int64] = [:]
    @Published public var gitBranch: String?
    @Published public var gitStatuses: [URL: GitFileStatus] = [:]
    @Published public var compareHighlights: [URL: FolderCompareResult] = [:]

    public var foldersFirst: Bool = true {
        didSet { applyFilterAndSort() }
    }
    public var showHiddenFiles: Bool = false {
        didSet { reload() }
    }

    public var onLookupFolderPreference: ((URL) -> FolderViewPreference?)?
    public var onSaveFolderPreference: ((URL, FolderViewPreference) -> Void)?

    private let fs = FileSystemService()
    private let searchEngine = SearchEngine()
    private let archiveService = ArchiveService()
    private let gitService = GitStatusService()
    private let watcher = DirectoryWatcher()
    private var loadTask: Task<Void, Never>?
    private var sizeTask: Task<Void, Never>?
    private var gitTask: Task<Void, Never>?
    private var closedTabs: [TabState] = []

    public var activeTab: TabState {
        get { tabs[min(activeTabIndex, max(0, tabs.count - 1))] }
        set {
            guard activeTabIndex < tabs.count else { return }
            tabs[activeTabIndex] = newValue
        }
    }

    public var currentURL: URL { activeTab.currentURL }
    public var isInsideArchive: Bool { activeTab.archiveLocation != nil }
    public var canGoBack: Bool { !activeTab.backStack.isEmpty || isInsideArchive }
    public var canGoForward: Bool { !activeTab.forwardStack.isEmpty }
    public var canGoUp: Bool { currentURL.path != "/" || isInsideArchive }

    public var selectedItems: [FileItem] {
        displayedItems.filter { selectedURLs.contains($0.url) }
    }

    public init(
        id: UUID = UUID(),
        initialURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        viewMode: ViewMode = .details
    ) {
        self.id = id
        self.tabs = [TabState(currentURL: initialURL, viewMode: viewMode)]
        reload()
    }

    public func navigate(to url: URL, recordHistory: Bool = true) {
        let standardized = url.standardizedFileURL
        tabs[activeTabIndex].archiveLocation = nil
        compareHighlights.removeAll()

        guard standardized != currentURL || isRecursiveSearch else {
            reload()
            return
        }

        if recordHistory {
            tabs[activeTabIndex].backStack.append(currentURL)
            tabs[activeTabIndex].forwardStack.removeAll()
        }
        tabs[activeTabIndex].currentURL = standardized
        if let savedPref = onLookupFolderPreference?(standardized) {
            tabs[activeTabIndex].viewMode = savedPref.viewMode
            tabs[activeTabIndex].sortColumn = savedPref.sortColumn
            tabs[activeTabIndex].sortAscending = savedPref.sortAscending
            tabs[activeTabIndex].groupBy = savedPref.groupBy
        }
        selectedURLs.removeAll()
        filterQuery = ""
        isRecursiveSearch = false
        reload()
    }

    public func enterArchive(archiveURL: URL, internalPath: String = "") {
        tabs[activeTabIndex].archiveLocation = ArchiveLocation(archiveURL: archiveURL, internalPath: internalPath)
        selectedURLs.removeAll()
        filterQuery = ""
        isRecursiveSearch = false
        reload()
    }

    public func goBack() {
        if let arch = activeTab.archiveLocation {
            if arch.internalPath.isEmpty {
                tabs[activeTabIndex].archiveLocation = nil
                reload()
            } else {
                let parent = (arch.internalPath as NSString).deletingLastPathComponent
                enterArchive(archiveURL: arch.archiveURL, internalPath: parent)
            }
            return
        }
        guard let prev = tabs[activeTabIndex].backStack.popLast() else { return }
        tabs[activeTabIndex].forwardStack.append(currentURL)
        tabs[activeTabIndex].currentURL = prev
        selectedURLs.removeAll()
        filterQuery = ""
        isRecursiveSearch = false
        reload()
    }

    public func goForward() {
        guard let next = tabs[activeTabIndex].forwardStack.popLast() else { return }
        tabs[activeTabIndex].backStack.append(currentURL)
        tabs[activeTabIndex].currentURL = next
        selectedURLs.removeAll()
        filterQuery = ""
        isRecursiveSearch = false
        reload()
    }

    public func goUp() {
        if let arch = activeTab.archiveLocation {
            if arch.internalPath.isEmpty {
                tabs[activeTabIndex].archiveLocation = nil
                reload()
            } else {
                let parent = (arch.internalPath as NSString).deletingLastPathComponent
                enterArchive(archiveURL: arch.archiveURL, internalPath: parent)
            }
            return
        }
        guard canGoUp else { return }
        navigate(to: currentURL.deletingLastPathComponent())
    }

    public func reload() {
        loadTask?.cancel()
        sizeTask?.cancel()
        gitTask?.cancel()

        if let arch = activeTab.archiveLocation {
            watcher.stop()
            isLoading = true
            errorMessage = nil
            gitBranch = nil
            gitStatuses = [:]
            loadTask = Task {
                do {
                    let entries = try await archiveService.listEntries(in: arch.archiveURL, subpath: arch.internalPath)
                    guard !Task.isCancelled else { return }
                    self.items = entries
                    self.applyFilterAndSort()
                    self.isLoading = false
                } catch {
                    guard !Task.isCancelled else { return }
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
            return
        }

        let url = currentURL
        let hidden = showHiddenFiles
        let comp = FileComparator(
            column: activeTab.sortColumn,
            ascending: activeTab.sortAscending,
            foldersFirst: foldersFirst
        )

        isLoading = true
        errorMessage = nil

        watcher.watch(url: url) { [weak self] in
            Task { @MainActor in
                self?.reloadWithoutRestartingWatcher()
            }
        }

        loadTask = Task {
            do {
                let loaded = try await fs.listDirectory(at: url, includeHidden: hidden, comparator: comp)
                guard !Task.isCancelled else { return }
                self.items = loaded
                self.applyFilterAndSort()
                self.isLoading = false
                self.computeFolderSizesAsync(for: loaded)
                self.fetchGitStatusAsync(for: url)
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.items = []
                self.displayedItems = []
                self.isLoading = false
            }
        }
    }

    private func reloadWithoutRestartingWatcher() {
        guard !isInsideArchive else { return }
        let url = currentURL
        let hidden = showHiddenFiles
        let comp = FileComparator(
            column: activeTab.sortColumn,
            ascending: activeTab.sortAscending,
            foldersFirst: foldersFirst
        )
        Task {
            if let loaded = try? await fs.listDirectory(at: url, includeHidden: hidden, comparator: comp) {
                self.items = loaded
                self.applyFilterAndSort()
                self.fetchGitStatusAsync(for: url)
            }
        }
    }

    private func fetchGitStatusAsync(for url: URL) {
        gitTask = Task {
            let snapshot = await gitService.fetchStatus(for: url)
            guard !Task.isCancelled else { return }
            self.gitBranch = snapshot?.branch
            self.gitStatuses = snapshot?.fileStatuses ?? [:]
        }
    }

    private func computeFolderSizesAsync(for items: [FileItem]) {
        let folders = items.filter { $0.isFolderContainer }.prefix(40)
        sizeTask = Task.detached(priority: .utility) { [fs] in
            for folder in folders {
                if Task.isCancelled { break }
                let size = await fs.calculateFolderSize(at: folder.url)
                if Task.isCancelled { break }
                await MainActor.run {
                    self.folderSizes[folder.url] = size
                }
            }
        }
    }

    public func runRecursiveSearch() {
        let query = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            isRecursiveSearch = false
            applyFilterAndSort()
            return
        }
        loadTask?.cancel()
        isRecursiveSearch = true
        isLoading = true
        let root = currentURL
        let hidden = showHiddenFiles
        loadTask = Task {
            let results = await searchEngine.searchRecursively(in: root, query: query, includeHidden: hidden)
            guard !Task.isCancelled else { return }
            self.displayedItems = results
            self.isLoading = false
        }
    }

    public func applyFilterAndSort() {
        guard !isRecursiveSearch else { return }
        let comp = FileComparator(
            column: activeTab.sortColumn,
            ascending: activeTab.sortAscending,
            foldersFirst: foldersFirst
        )
        let filtered = searchEngine.filter(items, query: filterQuery)
        displayedItems = comp.sort(filtered)
    }

    public func setSort(column: SortColumn) {
        if tabs[activeTabIndex].sortColumn == column {
            tabs[activeTabIndex].sortAscending.toggle()
        } else {
            tabs[activeTabIndex].sortColumn = column
            tabs[activeTabIndex].sortAscending = true
        }
        saveCurrentFolderPreference()
        applyFilterAndSort()
    }

    public func setViewMode(_ mode: ViewMode) {
        tabs[activeTabIndex].viewMode = mode
        saveCurrentFolderPreference()
    }

    public func setGroupBy(_ mode: GroupByMode) {
        tabs[activeTabIndex].groupBy = mode
        saveCurrentFolderPreference()
    }

    private func saveCurrentFolderPreference() {
        let tab = activeTab
        onSaveFolderPreference?(
            tab.currentURL,
            FolderViewPreference(
                viewMode: tab.viewMode,
                sortColumn: tab.sortColumn,
                sortAscending: tab.sortAscending,
                groupBy: tab.groupBy
            )
        )
    }

    // MARK: - Tabs

    public func openNewTab(at url: URL? = nil) {
        let target = url ?? currentURL
        let newTab = TabState(currentURL: target, viewMode: activeTab.viewMode)
        tabs.append(newTab)
        activeTabIndex = tabs.count - 1
        reload()
    }

    public func duplicateTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        var copy = tabs[index]
        copy = TabState(currentURL: copy.currentURL, viewMode: copy.viewMode)
        tabs.insert(copy, at: index + 1)
        activeTabIndex = index + 1
        reload()
    }

    public func togglePinTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        tabs[index].isPinned.toggle()
    }

    public func closeTab(at index: Int) {
        guard tabs.count > 1, index >= 0, index < tabs.count else { return }
        if tabs[index].isPinned { return }
        let removed = tabs.remove(at: index)
        closedTabs.append(removed)
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
        reload()
    }

    public func closeOtherTabs(except index: Int) {
        guard index >= 0, index < tabs.count else { return }
        let keep = tabs[index]
        tabs = tabs.enumerated().compactMap { i, tab in
            (i == index || tab.isPinned) ? tab : nil
        }
        if let newIdx = tabs.firstIndex(where: { $0.id == keep.id }) {
            activeTabIndex = newIdx
        } else {
            activeTabIndex = 0
        }
        reload()
    }

    public func closeTabsToRight(of index: Int) {
        guard index >= 0, index < tabs.count - 1 else { return }
        tabs = tabs.enumerated().compactMap { i, tab in
            (i <= index || tab.isPinned) ? tab : nil
        }
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
        reload()
    }

    public func reopenClosedTab() {
        guard let last = closedTabs.popLast() else { return }
        tabs.append(last)
        activeTabIndex = tabs.count - 1
        reload()
    }

    public func selectTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        activeTabIndex = index
        selectedURLs.removeAll()
        reload()
    }
}
