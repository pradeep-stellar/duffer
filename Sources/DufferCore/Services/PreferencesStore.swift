import Foundation

public enum BackspaceBehavior: String, Codable, CaseIterable, Sendable {
    case goUp = "Go Up One Folder"
    case goBack = "Go Back in History"
}

public struct PinnedLocation: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let symbolName: String

    public var url: URL { URL(fileURLWithPath: path) }

    public init(name: String, path: String, symbolName: String = "folder") {
        self.name = name
        self.path = path
        self.symbolName = symbolName
    }
}

public struct FolderViewPreference: Codable, Hashable, Sendable {
    public var viewMode: ViewMode
    public var sortColumn: SortColumn
    public var sortAscending: Bool
    public var groupBy: GroupByMode

    public init(
        viewMode: ViewMode = .details,
        sortColumn: SortColumn = .name,
        sortAscending: Bool = true,
        groupBy: GroupByMode = .none
    ) {
        self.viewMode = viewMode
        self.sortColumn = sortColumn
        self.sortAscending = sortAscending
        self.groupBy = groupBy
    }
}

public struct DufferPreferences: Codable, Sendable {
    public var foldersFirst: Bool = true
    public var showHiddenFiles: Bool = false
    public var showFileExtensions: Bool = true
    public var backspaceBehavior: BackspaceBehavior = .goUp
    public var defaultViewMode: ViewMode = .details
    public var gridIconSize: Double = 72
    public var showStatusBar: Bool = true
    public var showPreviewPane: Bool = false
    public var dualPaneEnabled: Bool = false
    public var externalEditorCommand: String = "code"
    public var externalTerminalApp: String = "Terminal"
    public var pinnedLocations: [PinnedLocation]
    public var folderPreferences: [String: FolderViewPreference] = [:]
    public var visibleColumns: [String] = ["name", "dateModified", "type", "size", "git", "permissions"]

    public init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.pinnedLocations = [
            PinnedLocation(name: "Home", path: home, symbolName: "house"),
            PinnedLocation(name: "Desktop", path: "\(home)/Desktop", symbolName: "menubar.dock.rectangle"),
            PinnedLocation(name: "Documents", path: "\(home)/Documents", symbolName: "doc"),
            PinnedLocation(name: "Downloads", path: "\(home)/Downloads", symbolName: "arrow.down.circle")
        ]
    }
}

public struct SessionState: Codable, Sendable {
    public var leftPaneTabs: [String]
    public var leftActiveTabIndex: Int
    public var rightPaneTabs: [String]
    public var rightActiveTabIndex: Int
    public var dualPaneEnabled: Bool

    public init(
        leftPaneTabs: [String] = [],
        leftActiveTabIndex: Int = 0,
        rightPaneTabs: [String] = [],
        rightActiveTabIndex: Int = 0,
        dualPaneEnabled: Bool = false
    ) {
        self.leftPaneTabs = leftPaneTabs
        self.leftActiveTabIndex = leftActiveTabIndex
        self.rightPaneTabs = rightPaneTabs
        self.rightActiveTabIndex = rightActiveTabIndex
        self.dualPaneEnabled = dualPaneEnabled
    }
}

@MainActor
public final class PreferencesStore: ObservableObject {
    @Published public var preferences: DufferPreferences {
        didSet { savePreferences() }
    }

    private let appSupportDir: URL
    private var prefsURL: URL { appSupportDir.appendingPathComponent("preferences.json") }
    private var sessionURL: URL { appSupportDir.appendingPathComponent("session.json") }

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Duffer", isDirectory: true)
        self.appSupportDir = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: base.appendingPathComponent("preferences.json")),
           let decoded = try? JSONDecoder().decode(DufferPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = DufferPreferences()
        }
    }

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            try? data.write(to: prefsURL, options: .atomic)
        }
    }

    public func saveSession(_ session: SessionState) {
        if let data = try? JSONEncoder().encode(session) {
            try? data.write(to: sessionURL, options: .atomic)
        }
    }

    public func loadSession() -> SessionState? {
        guard let data = try? Data(contentsOf: sessionURL) else { return nil }
        return try? JSONDecoder().decode(SessionState.self, from: data)
    }
}
