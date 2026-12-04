import AppKit
import DufferCore
import SwiftUI

@main
struct DufferApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppStateViewModel()

    var body: some Scene {
        WindowGroup("Duffer") {
            MainWindowView(appState: appState)
                .frame(minWidth: 860, minHeight: 540)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    appState.saveSession()
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Tab") {
                    appState.activePane.openNewTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Reopen Closed Tab") {
                    appState.activePane.reopenClosedTab()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("Close Tab") {
                    appState.activePane.closeTab(at: appState.activePane.activeTabIndex)
                }
                .keyboardShortcut("w", modifiers: .command)

                Divider()

                Button("New Folder") {
                    appState.createNewFolder()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("New Text File") {
                    appState.createNewFile()
                }
            }

            CommandGroup(replacing: .undoRedo) {
                Button(appState.undoHistory.undoTitle) {
                    appState.performUndo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!appState.undoHistory.canUndo)

                Button(appState.undoHistory.redoTitle) {
                    appState.performRedo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!appState.undoHistory.canRedo)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Cut") {
                    appState.cutSelection()
                }
                .keyboardShortcut("x", modifiers: .command)

                Button("Copy") {
                    appState.copySelection()
                }
                .keyboardShortcut("c", modifiers: .command)

                Button("Paste") {
                    appState.pasteIntoActivePane()
                }
                .keyboardShortcut("v", modifiers: .command)

                Button("Copy Path") {
                    appState.copySelectedPaths()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Divider()

                Button("Select All") {
                    let all = Set(appState.activePane.displayedItems.map(\.url))
                    appState.activePane.selectedURLs = all
                }
                .keyboardShortcut("a", modifiers: .command)

                Button("Batch Rename...") {
                    appState.showBatchRenameSheet = true
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Properties") {
                    appState.showPropertiesForSelection()
                }
                .keyboardShortcut("i", modifiers: .command)
            }

            CommandMenu("Navigation") {
                Button("Edit Address Bar") {
                    appState.addressBarEditTrigger = UUID()
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("Focus Filter / Search") {
                    appState.searchFocusTrigger = UUID()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Back") {
                    appState.activePane.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("Forward") {
                    appState.activePane.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("Up One Folder") {
                    appState.activePane.goUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Button("Refresh") {
                    appState.activePane.reload()
                }
                .keyboardShortcut("r", modifiers: .command)
            }

            CommandMenu("View") {
                Button("Toggle Dual Pane") {
                    appState.toggleDualPane()
                }
                .keyboardShortcut("\\", modifiers: .command)

                Button("Toggle Preview Pane") {
                    appState.togglePreviewPane()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Button("Toggle Hidden Files") {
                    appState.toggleHiddenFiles()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button("Toggle Terminal Drawer") {
                    appState.showTerminalDrawer.toggle()
                }
                .keyboardShortcut("`", modifiers: .control)

                Button("Command Palette") {
                    appState.showCommandPalette.toggle()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }

        Settings {
            SettingsView(preferencesStore: appState.preferencesStore)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
