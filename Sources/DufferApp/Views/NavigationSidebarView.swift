import DufferCore
import SwiftUI

struct NavigationSidebarView: View {
    @ObservedObject var appState: AppStateViewModel
    @State private var expandedTreeURLs: Set<URL> = [FileManager.default.homeDirectoryForCurrentUser]

    var body: some View {
        List {
            Section("Quick Access") {
                ForEach(appState.preferencesStore.preferences.pinnedLocations) { loc in
                    SidebarLocationRow(
                        title: loc.name,
                        symbol: loc.symbolName,
                        isSelected: appState.activePane.currentURL.standardizedFileURL == loc.url.standardizedFileURL
                    ) {
                        appState.activePane.navigate(to: loc.url)
                    }
                    .contextMenu {
                        Button("Open in New Tab") {
                            appState.activePane.openNewTab(at: loc.url)
                        }
                        Button("Open in Other Pane") {
                            if !appState.dualPaneEnabled { appState.dualPaneEnabled = true }
                            appState.inactivePane.navigate(to: loc.url)
                        }
                        Divider()
                        Button("Unpin from Quick Access", role: .destructive) {
                            appState.preferencesStore.preferences.pinnedLocations.removeAll { $0.id == loc.id }
                        }
                    }
                }
            }

            Section("Folder Tree") {
                FolderTreeNodeView(
                    url: FileManager.default.homeDirectoryForCurrentUser,
                    title: "Home",
                    appState: appState,
                    expandedURLs: $expandedTreeURLs,
                    depth: 0
                )
                FolderTreeNodeView(
                    url: URL(fileURLWithPath: "/"),
                    title: "Macintosh HD",
                    appState: appState,
                    expandedURLs: $expandedTreeURLs,
                    depth: 0
                )
            }

            Section("Drives & Locations") {
                ForEach(appState.volumes) { vol in
                    HStack {
                        SidebarLocationRow(
                            title: vol.name,
                            symbol: vol.isRemovable ? "externaldrive" : "internaldrive",
                            isSelected: appState.activePane.currentURL.standardizedFileURL == vol.url.standardizedFileURL
                        ) {
                            appState.activePane.navigate(to: vol.url)
                        }
                        if vol.isEjectable {
                            Button {
                                try? NSWorkspace.shared.unmountAndEjectDevice(at: vol.url)
                                appState.refreshVolumes()
                            } label: {
                                Image(systemName: "eject")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let trashURL = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first {
                    SidebarLocationRow(
                        title: "Trash",
                        symbol: "trash",
                        isSelected: appState.activePane.currentURL.standardizedFileURL == trashURL.standardizedFileURL
                    ) {
                        appState.activePane.navigate(to: trashURL)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 190, idealWidth: 220, maxWidth: 300)
    }
}

private struct SidebarLocationRow: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isSelected ? Color.accentColor.opacity(0.85) : Color.clear)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .cornerRadius(5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct FolderTreeNodeView: View {
    let url: URL
    let title: String
    @ObservedObject var appState: AppStateViewModel
    @Binding var expandedURLs: Set<URL>
    let depth: Int

    @State private var children: [FileItem]?
    private let fs = FileSystemService()

    private var isExpanded: Bool {
        expandedURLs.contains(url.standardizedFileURL)
    }

    private var isSelected: Bool {
        appState.activePane.currentURL.standardizedFileURL == url.standardizedFileURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Button {
                    toggleExpand()
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)

                Button {
                    appState.activePane.navigate(to: url)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(isSelected ? Color.white : Color.blue)
                        Text(title)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 4)
                    .background(isSelected ? Color.accentColor.opacity(0.85) : Color.clear)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .cornerRadius(4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, CGFloat(depth * 12))

            if isExpanded {
                let subdirs = children ?? loadChildren()
                ForEach(subdirs.prefix(60)) { child in
                    FolderTreeNodeView(
                        url: child.url,
                        title: child.name,
                        appState: appState,
                        expandedURLs: $expandedURLs,
                        depth: depth + 1
                    )
                }
            }
        }
        .onAppear {
            if isExpanded && children == nil {
                children = loadChildren()
            }
        }
    }

    private func toggleExpand() {
        let key = url.standardizedFileURL
        if expandedURLs.contains(key) {
            expandedURLs.remove(key)
        } else {
            if children == nil {
                children = loadChildren()
            }
            expandedURLs.insert(key)
        }
    }

    private func loadChildren() -> [FileItem] {
        fs.listSubdirectories(at: url, includeHidden: appState.preferencesStore.preferences.showHiddenFiles)
    }
}
