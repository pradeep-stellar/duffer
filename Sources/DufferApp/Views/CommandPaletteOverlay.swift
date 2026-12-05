import DufferCore
import SwiftUI

struct PaletteAction: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let symbol: String
    let shortcut: String
    let perform: @MainActor () -> Void
}

struct CommandPaletteOverlay: View {
    @ObservedObject var appState: AppStateViewModel
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isFocused: Bool

    private var allActions: [PaletteAction] {
        var actions: [PaletteAction] = [
            PaletteAction(title: "New Folder", subtitle: "Create a folder in active pane", symbol: "folder.badge.plus", shortcut: "⌘⇧N") {
                appState.createNewFolder()
            },
            PaletteAction(title: "New Text File", subtitle: "Create New Text Document.txt", symbol: "doc.badge.plus", shortcut: "") {
                appState.createNewFile()
            },
            PaletteAction(title: "Toggle Dual Pane", subtitle: "Split view side-by-side", symbol: "rectangle.split.2x1", shortcut: "⌘\\") {
                appState.toggleDualPane()
            },
            PaletteAction(title: "Toggle Preview Pane", subtitle: "Show or hide right preview inspector", symbol: "sidebar.right", shortcut: "⌥P") {
                appState.togglePreviewPane()
            },
            PaletteAction(title: "Toggle Terminal Drawer", subtitle: "Open embedded shell at current folder", symbol: "terminal", shortcut: "⌃`") {
                appState.showTerminalDrawer.toggle()
            },
            PaletteAction(title: "Toggle Hidden Files", subtitle: "Show or hide dotfiles", symbol: "eye", shortcut: "⌘⇧.") {
                appState.toggleHiddenFiles()
            },
            PaletteAction(title: "Toggle Folders First", subtitle: "Group folders at top when sorting", symbol: "folder.fill", shortcut: "") {
                appState.toggleFoldersFirst()
            },
            PaletteAction(title: "Batch Rename", subtitle: "Regex, find/replace, and numbering", symbol: "pencil.and.list.clipboard", shortcut: "⌘⇧R") {
                appState.showBatchRenameSheet = true
            },
            PaletteAction(title: "Edit Address Bar", subtitle: "Type or paste a path", symbol: "link", shortcut: "⌘L") {
                appState.addressBarEditTrigger = UUID()
            },
            PaletteAction(title: "Copy Path", subtitle: "Copy selected or current path", symbol: "doc.on.clipboard", shortcut: "⌘⇧C") {
                appState.copySelectedPaths()
            },
            PaletteAction(title: "Open in External Terminal", subtitle: "Launch Terminal.app at active folder", symbol: "apple.terminal", shortcut: "") {
                appState.openInExternalTerminal()
            },
            PaletteAction(title: "Open in Editor", subtitle: "Open selection in configured editor", symbol: "chevron.left.forwardslash.chevron.right", shortcut: "") {
                appState.openInExternalEditor()
            },
            PaletteAction(title: "New Tab", subtitle: "Open a new tab in active pane", symbol: "plus.square", shortcut: "⌘T") {
                appState.activePane.openNewTab()
            },
            PaletteAction(title: "Reopen Closed Tab", subtitle: "Restore last closed tab", symbol: "arrow.uturn.backward", shortcut: "⌘⇧T") {
                appState.activePane.reopenClosedTab()
            }
        ]

        for loc in appState.preferencesStore.preferences.pinnedLocations {
            actions.append(
                PaletteAction(title: "Go to \(loc.name)", subtitle: loc.path, symbol: loc.symbolName, shortcut: "") {
                    appState.activePane.navigate(to: loc.url)
                }
            )
        }
        return actions
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allActions }
        return allActions.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.subtitle.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    appState.showCommandPalette = false
                }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "command")
                        .foregroundStyle(.secondary)
                    TextField("Type a command or folder...", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .focused($isFocused)
                        .onSubmit {
                            runSelected()
                        }
                        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
                        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
                        .onChange(of: query) { selectedIndex = 0 }
                        .onExitCommand {
                            appState.showCommandPalette = false
                        }
                }
                .padding(12)

                Divider()

                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filteredActions.enumerated()), id: \.element.id) { idx, action in
                            HStack(spacing: 10) {
                                Image(systemName: action.symbol)
                                    .frame(width: 18)
                                    .foregroundStyle(idx == selectedIndex ? Color.white : Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(action.title)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(action.subtitle)
                                        .font(.system(size: 11))
                                        .opacity(0.75)
                                }
                                Spacer()
                                if !action.shortcut.isEmpty {
                                    Text(action.shortcut)
                                        .font(.system(size: 11, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.08))
                                        .cornerRadius(4)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(idx == selectedIndex ? Color.accentColor : Color.clear)
                            .foregroundStyle(idx == selectedIndex ? Color.white : Color.primary)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                            .id(idx)
                            .onTapGesture {
                                action.perform()
                                appState.showCommandPalette = false
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 320)
                .onChange(of: selectedIndex) { proxy.scrollTo(selectedIndex) }
                }
            }
            .frame(width: 520)
            .background(Color(nsColor: .windowBackgroundColor))
            .cornerRadius(10)
            .shadow(radius: 20)
            .padding(.top, 70)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .onAppear {
            isFocused = true
        }
    }

    private func moveSelection(_ delta: Int) {
        let count = filteredActions.count
        guard count > 0 else { return }
        selectedIndex = (min(selectedIndex, count - 1) + delta + count) % count
    }

    private func runSelected() {
        let list = filteredActions
        guard !list.isEmpty else { return }
        let idx = min(selectedIndex, list.count - 1)
        list[idx].perform()
        appState.showCommandPalette = false
    }
}
