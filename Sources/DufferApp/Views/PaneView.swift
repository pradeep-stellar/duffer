import DufferCore
import SwiftUI

struct PaneView: View {
    @ObservedObject var pane: PaneViewModel
    @ObservedObject var appState: AppStateViewModel
    let side: ActivePaneSide

    @FocusState private var isSearchFocused: Bool

    private var isActivePane: Bool {
        appState.activeSide == side
    }

    var body: some View {
        VStack(spacing: 0) {
            tabStrip
            Divider()
            navigationBar
            Divider()
            if let arch = pane.activeTab.archiveLocation {
                HStack(spacing: 8) {
                    Image(systemName: "doc.zipper")
                        .foregroundStyle(Color.accentColor)
                    Text("Browsing Archive: \(arch.archiveURL.lastPathComponent)\(arch.internalPath.isEmpty ? "" : "/\(arch.internalPath)")")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Button("Exit Archive") {
                        pane.tabs[pane.activeTabIndex].archiveLocation = nil
                        pane.reload()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.1))
                Divider()
            }
            contentArea
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(
                    appState.dualPaneEnabled && isActivePane ? Color.accentColor.opacity(0.75) : Color.clear,
                    lineWidth: 2
                )
        )
        .onChange(of: appState.searchFocusTrigger) { _, _ in
            if isActivePane {
                isSearchFocused = true
            }
        }
        .onChange(of: pane.selectedURLs) { _, newSelection in
            if isActivePane {
                QuickLookCoordinator.shared.updateSelectionIfVisible(urls: Array(newSelection))
            }
        }
    }

    // MARK: - Tab Strip

    private var tabStrip: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { index, tab in
                        let isSelected = index == pane.activeTabIndex
                        HStack(spacing: 6) {
                            if tab.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Image(systemName: tab.archiveLocation != nil ? "doc.zipper" : "folder")
                                .font(.system(size: 10.5))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            Text(tab.title)
                                .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                                .lineLimit(1)
                            if pane.tabs.count > 1 && !tab.isPinned {
                                Button {
                                    pane.closeTab(at: index)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isSelected ? Color(nsColor: .textBackgroundColor) : Color.clear)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            appState.activeSide = side
                            pane.selectTab(at: index)
                        }
                        .contextMenu {
                            Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") {
                                pane.togglePinTab(at: index)
                            }
                            Button("Duplicate Tab") {
                                pane.duplicateTab(at: index)
                            }
                            Divider()
                            Button("Close Other Tabs") {
                                pane.closeOtherTabs(except: index)
                            }
                            Button("Close Tabs to Right") {
                                pane.closeTabsToRight(of: index)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }

            Button {
                appState.activeSide = side
                pane.openNewTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .help("New Tab (Cmd+T)")
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Navigation & Filter Bar

    private var navigationBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Button {
                    appState.activeSide = side
                    pane.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(!pane.canGoBack)
                .help("Back")

                Button {
                    appState.activeSide = side
                    pane.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(!pane.canGoForward)
                .help("Forward")

                Button {
                    appState.activeSide = side
                    pane.goUp()
                } label: {
                    Image(systemName: "arrow.up")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(!pane.canGoUp)
                .help("Up One Level (Backspace / Alt+Up)")

                Button {
                    appState.activeSide = side
                    pane.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Refresh (F5 / Cmd+R)")
            }

            AddressBarView(
                pane: pane,
                editTrigger: isActivePane ? appState.addressBarEditTrigger : UUID()
            )

            // Instant Filter / Recursive Search
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter (ext:swift, size:>1MB)", text: $pane.filterQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .focused($isSearchFocused)
                    .onSubmit {
                        pane.runRecursiveSearch()
                    }
                if !pane.filterQuery.isEmpty {
                    Button {
                        pane.filterQuery = ""
                        pane.isRecursiveSearch = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 190, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
            )

            Picker("", selection: Binding(
                get: { pane.activeTab.viewMode },
                set: { pane.setViewMode($0) }
            )) {
                Image(systemName: "list.bullet").tag(ViewMode.details)
                Image(systemName: "list.dash").tag(ViewMode.list)
                Image(systemName: "square.grid.2x2").tag(ViewMode.grid)
            }
            .pickerStyle(.segmented)
            .frame(width: 96)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Content Area

    @ViewBuilder
    private var contentArea: some View {
        if let err = pane.errorMessage {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28))
                    .foregroundStyle(.orange)
                Text(err)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Button("Go Home") {
                    pane.navigate(to: FileManager.default.homeDirectoryForCurrentUser)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch pane.activeTab.viewMode {
            case .details:
                ExplorerTableView(pane: pane, appState: appState, side: side) {
                    let urls = pane.selectedItems.map(\.url)
                    QuickLookCoordinator.shared.togglePreview(urls: urls)
                }
            case .list:
                FileCompactListView(pane: pane, appState: appState, side: side)
            case .grid:
                FileGridView(pane: pane, appState: appState, side: side)
            }
        }
    }
}
