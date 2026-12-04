import DufferCore
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var appState: AppStateViewModel

    private let fs = FileSystemService()

    private static let byteFormatter: ByteCountFormatter = {
        let bf = ByteCountFormatter()
        bf.countStyle = .file
        return bf
    }()

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HSplitView {
                    NavigationSidebarView(appState: appState)

                    VStack(spacing: 0) {
                        HSplitView {
                            PaneView(pane: appState.leftPane, appState: appState, side: .left)
                                .frame(minWidth: 320)

                            if appState.dualPaneEnabled {
                                PaneView(pane: appState.rightPane, appState: appState, side: .right)
                                    .frame(minWidth: 320)
                            }
                        }

                        if appState.showTerminalDrawer {
                            Divider()
                            TerminalDrawerView(workingDirectory: appState.activePane.currentURL) {
                                appState.showTerminalDrawer = false
                            }
                        }
                    }

                    if appState.showPreviewPane {
                        PreviewPaneView(item: appState.activePane.selectedItems.first)
                    }
                }

                if appState.preferencesStore.preferences.showStatusBar {
                    Divider()
                    statusBar
                }
            }

            if appState.showCommandPalette {
                CommandPaletteOverlay(appState: appState)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    appState.createNewFolder()
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                .help("New Folder (Cmd+Shift+N)")

                Button {
                    appState.toggleDualPane()
                } label: {
                    Label("Split View", systemImage: "rectangle.split.2x1")
                }
                .help("Toggle Dual Pane (Cmd+\\)")

                if appState.dualPaneEnabled {
                    Button {
                        appState.toggleCompareFolders()
                    } label: {
                        Label("Compare", systemImage: appState.isCompareMode ? "arrow.left.arrow.right.circle.fill" : "arrow.left.arrow.right.circle")
                    }
                    .help("Compare Left & Right Folders")
                }

                Button {
                    appState.togglePreviewPane()
                } label: {
                    Label("Preview", systemImage: "sidebar.right")
                }
                .help("Toggle Preview Pane (Cmd+Shift+P)")

                Button {
                    appState.toggleHiddenFiles()
                } label: {
                    Label("Hidden Files", systemImage: appState.preferencesStore.preferences.showHiddenFiles ? "eye.fill" : "eye.slash")
                }
                .help("Toggle Hidden Files (Cmd+Shift+.)")

                Button {
                    appState.showTerminalDrawer.toggle()
                } label: {
                    Label("Terminal", systemImage: "terminal")
                }
                .help("Toggle Terminal Drawer (Ctrl+`)")

                Button {
                    appState.showCommandPalette.toggle()
                } label: {
                    Label("Commands", systemImage: "command")
                }
                .help("Command Palette (Cmd+K)")
            }
        }
        .sheet(isPresented: $appState.showBatchRenameSheet) {
            BatchRenameSheet(appState: appState)
        }
        .sheet(item: $appState.propertiesItem) { item in
            PropertiesSheet(item: item) {
                appState.activePane.reload()
            }
        }
        .sheet(item: $appState.activeConflict) { conflict in
            ConflictResolutionSheet(conflict: conflict)
        }
        .alert("Error", isPresented: Binding(
            get: { appState.alertError != nil },
            set: { if !$0 { appState.alertError = nil } }
        )) {
            Button("OK") { appState.alertError = nil }
        } message: {
            Text(appState.alertError ?? "")
        }
    }

    private var statusBar: some View {
        let pane = appState.activePane
        let selected = pane.selectedItems
        let selectedBytes = selected.compactMap(\.size).reduce(0, +)
        let freeSpace = fs.availableDiskSpace(at: pane.currentURL)

        return HStack(spacing: 12) {
            Text("\(pane.displayedItems.count) item(s)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            if !selected.isEmpty {
                Divider().frame(height: 12)
                let sizeText = selectedBytes > 0 ? " (\(Self.byteFormatter.string(fromByteCount: selectedBytes)))" : ""
                Text("\(selected.count) selected\(sizeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let transfer = appState.activeTransfer {
                Divider().frame(height: 12)
                HStack(spacing: 6) {
                    ProgressView(value: transfer.fractionCompleted)
                        .frame(width: 80)
                    Text("\(transfer.title): \(transfer.currentFileName)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if let branch = pane.gitBranch {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 10))
                    Text(branch)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.accentColor.opacity(0.15))
                .cornerRadius(4)
            }

            if let free = freeSpace {
                Text("\(Self.byteFormatter.string(fromByteCount: free)) available")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct ConflictResolutionSheet: View {
    let conflict: ConflictPromptState
    @State private var applyToAll: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("File Already Exists")
                        .font(.headline)
                    Text("\"\(conflict.destinationURL.lastPathComponent)\" already exists in the destination folder.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle("Do this for all remaining conflicts", isOn: $applyToAll)

            HStack {
                Button("Skip") {
                    conflict.resolve(ConflictDecision(resolution: .skip, applyToAll: applyToAll))
                }
                Spacer()
                Button("Keep Both") {
                    conflict.resolve(ConflictDecision(resolution: .keepBoth, applyToAll: applyToAll))
                }
                Button("Replace") {
                    conflict.resolve(ConflictDecision(resolution: .replace, applyToAll: applyToAll))
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
