import AppKit
import DufferCore
import SwiftUI

struct ExplorerTableView: NSViewRepresentable {
    @ObservedObject var pane: PaneViewModel
    @ObservedObject var appState: AppStateViewModel
    let side: ActivePaneSide
    let onToggleQuickLook: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(pane: pane, appState: appState, side: side, onToggleQuickLook: onToggleQuickLook)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let tableView = ExplorerNSTableView()
        tableView.coordinator = context.coordinator
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 6, height: 2)
        tableView.style = .plain
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        let columns: [(id: String, title: String, width: CGFloat, sort: SortColumn?)] = [
            ("name", "Name", 290, .name),
            ("dateModified", "Date Modified", 150, .dateModified),
            ("type", "Type", 125, .type),
            ("size", "Size", 85, .size),
            ("git", "Git", 45, nil),
            ("permissions", "Permissions", 90, nil)
        ]

        for col in columns {
            let tc = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(col.id))
            tc.title = col.title
            tc.width = col.width
            tc.minWidth = 60
            if let sort = col.sort {
                tc.sortDescriptorPrototype = NSSortDescriptor(key: sort.rawValue, ascending: true)
            }
            tableView.addTableColumn(tc)
        }

        let menu = NSMenu()
        menu.delegate = context.coordinator
        tableView.menu = menu

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.pane = pane
        context.coordinator.appState = appState
        context.coordinator.onToggleQuickLook = onToggleQuickLook

        guard let tableView = context.coordinator.tableView else { return }
        context.coordinator.syncFromViewModel(tableView: tableView)
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
        var pane: PaneViewModel
        var appState: AppStateViewModel
        let side: ActivePaneSide
        var onToggleQuickLook: () -> Void
        weak var tableView: ExplorerNSTableView?

        private var cachedItems: [FileItem] = []
        private var cachedCutURLs: Set<URL> = []
        private var cachedGitStatuses: [URL: GitFileStatus] = [:]
        private var cachedCompare: [URL: FolderCompareResult] = [:]
        private var isUpdatingSelection = false

        private static let dateFormatter: DateFormatter = {
            let df = DateFormatter()
            df.dateStyle = .medium
            df.timeStyle = .short
            return df
        }()

        private static let byteFormatter: ByteCountFormatter = {
            let bf = ByteCountFormatter()
            bf.countStyle = .file
            return bf
        }()

        init(pane: PaneViewModel, appState: AppStateViewModel, side: ActivePaneSide, onToggleQuickLook: @escaping () -> Void) {
            self.pane = pane
            self.appState = appState
            self.side = side
            self.onToggleQuickLook = onToggleQuickLook
        }

        func syncFromViewModel(tableView: ExplorerNSTableView) {
            let newItems = pane.displayedItems
            let newCut = appState.clipboard.cutItemURLs
            let newGit = pane.gitStatuses
            let newCompare = pane.compareHighlights

            if newItems != cachedItems || newCut != cachedCutURLs || newGit != cachedGitStatuses || newCompare != cachedCompare {
                cachedItems = newItems
                cachedCutURLs = newCut
                cachedGitStatuses = newGit
                cachedCompare = newCompare
                tableView.reloadData()
            }

            // Sync selection
            let desiredRows = IndexSet(cachedItems.enumerated().compactMap { idx, item in
                pane.selectedURLs.contains(item.url) ? idx : nil
            })
            if tableView.selectedRowIndexes != desiredRows {
                isUpdatingSelection = true
                tableView.selectRowIndexes(desiredRows, byExtendingSelection: false)
                isUpdatingSelection = false
            }

            // Trigger inline rename if requested
            if let renameURL = pane.renamingURL,
               let row = cachedItems.firstIndex(where: { $0.url == renameURL }) {
                pane.renamingURL = nil
                beginInlineRename(atRow: row)
            }
        }

        // MARK: - DataSource

        func numberOfRows(in tableView: NSTableView) -> Int {
            cachedItems.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < cachedItems.count, let colId = tableColumn?.identifier.rawValue else { return nil }
            let item = cachedItems[row]
            let isCut = appState.clipboard.isCut(item.url)

            if colId == "name" {
                let cellId = NSUserInterfaceItemIdentifier("NameCell")
                let cell = (tableView.makeView(withIdentifier: cellId, owner: nil) as? NameTableCellView) ?? NameTableCellView(identifier: cellId)
                let icon = NSWorkspace.shared.icon(forFile: item.url.path)
                icon.size = NSSize(width: 16, height: 16)
                cell.iconView.image = icon
                cell.representedURL = item.url
                if !item.isFolderContainer {
                    Task { [weak cell] in
                        // Replace the generic icon with a Quick Look thumbnail; skip if the row was reused.
                        guard let thumb = await FileThumbnails.thumbnail(for: item), cell?.representedURL == item.url else { return }
                        cell?.iconView.image = thumb
                    }
                }
                cell.textField?.stringValue = displayName(for: item)
                cell.textField?.isEditable = false
                cell.textField?.delegate = self
                cell.alphaValue = (isCut || item.isHidden) ? 0.5 : 1.0
                return cell
            } else {
                let cellId = NSUserInterfaceItemIdentifier("TextCell_\(colId)")
                let cell = (tableView.makeView(withIdentifier: cellId, owner: nil) as? NSTableCellView) ?? {
                    let c = NSTableCellView()
                    c.identifier = cellId
                    let tf = NSTextField(labelWithString: "")
                    tf.lineBreakMode = .byTruncatingTail
                    tf.font = NSFont.systemFont(ofSize: 12)
                    tf.translatesAutoresizingMaskIntoConstraints = false
                    c.addSubview(tf)
                    c.textField = tf
                    NSLayoutConstraint.activate([
                        tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4),
                        tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -4),
                        tf.centerYAnchor.constraint(equalTo: c.centerYAnchor)
                    ])
                    return c
                }()

                switch colId {
                case "dateModified":
                    cell.textField?.stringValue = item.dateModified.map { Self.dateFormatter.string(from: $0) } ?? "—"
                    cell.textField?.textColor = NSColor.secondaryLabelColor
                case "type":
                    cell.textField?.stringValue = item.localizedTypeDescription
                    cell.textField?.textColor = NSColor.secondaryLabelColor
                case "size":
                    if item.isFolderContainer {
                        if let folderSize = pane.folderSizes[item.url] {
                            cell.textField?.stringValue = Self.byteFormatter.string(fromByteCount: folderSize)
                        } else {
                            cell.textField?.stringValue = "—"
                        }
                    } else if let size = item.size {
                        cell.textField?.stringValue = Self.byteFormatter.string(fromByteCount: size)
                    } else {
                        cell.textField?.stringValue = "—"
                    }
                    cell.textField?.alignment = NSTextAlignment.right
                    cell.textField?.textColor = NSColor.secondaryLabelColor
                case "git":
                    if let status = cachedGitStatuses[item.url.standardizedFileURL] {
                        cell.textField?.stringValue = status.rawValue
                        cell.textField?.alignment = NSTextAlignment.center
                        cell.textField?.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
                        switch status {
                        case .modified: cell.textField?.textColor = NSColor.systemOrange
                        case .added: cell.textField?.textColor = NSColor.systemGreen
                        case .deleted, .conflict: cell.textField?.textColor = NSColor.systemRed
                        case .untracked, .renamed: cell.textField?.textColor = NSColor.secondaryLabelColor
                        }
                    } else {
                        cell.textField?.stringValue = ""
                    }
                case "permissions":
                    cell.textField?.stringValue = item.formattedPermissions
                    cell.textField?.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
                    cell.textField?.textColor = NSColor.secondaryLabelColor
                default:
                    cell.textField?.stringValue = ""
                }
                cell.alphaValue = isCut ? 0.5 : 1.0
                return cell
            }
        }

        private func displayName(for item: FileItem) -> String {
            if appState.preferencesStore.preferences.showFileExtensions || item.isFolderContainer {
                return item.name
            }
            return item.stem
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdatingSelection, let tableView else { return }
            appState.activeSide = side
            let urls = Set(tableView.selectedRowIndexes.compactMap { idx in
                idx < cachedItems.count ? cachedItems[idx].url : nil
            })
            pane.selectedURLs = urls
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let first = tableView.sortDescriptors.first,
                  let key = first.key,
                  let col = SortColumn(rawValue: key) else { return }
            pane.tabs[pane.activeTabIndex].sortColumn = col
            pane.tabs[pane.activeTabIndex].sortAscending = first.ascending
            pane.applyFilterAndSort()
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let tableView else { return }
            let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
            guard row >= 0, row < cachedItems.count else { return }
            appState.activeSide = side
            appState.openItem(cachedItems[row], in: pane)
        }

        // MARK: - Inline F2 Rename (Stem-only selection)

        func beginInlineRename(atRow row: Int? = nil) {
            guard let tableView else { return }
            let targetRow = row ?? tableView.selectedRow
            guard targetRow >= 0, targetRow < cachedItems.count else { return }
            let item = cachedItems[targetRow]
            tableView.scrollRowToVisible(targetRow)

            guard let cell = tableView.view(atColumn: 0, row: targetRow, makeIfNecessary: true) as? NameTableCellView,
                  let tf = cell.textField else { return }

            tf.stringValue = item.name
            tf.isEditable = true
            tf.tag = targetRow
            tableView.window?.makeFirstResponder(tf)

            if let editor = tf.currentEditor() {
                let stemLength = (item.stem as NSString).length
                if !item.isFolderContainer && !item.fileExtension.isEmpty && stemLength > 0 {
                    editor.selectedRange = NSRange(location: 0, length: stemLength)
                } else {
                    editor.selectAll(nil)
                }
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            tf.isEditable = false
            let row = tf.tag
            guard row >= 0, row < cachedItems.count else { return }
            let item = cachedItems[row]
            let newName = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !newName.isEmpty && newName != item.name {
                appState.renameItem(at: item.url, to: newName)
            } else {
                tf.stringValue = displayName(for: item)
            }
        }

        // MARK: - Drag & Drop

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard row < cachedItems.count else { return nil }
            return cachedItems[row].url as NSURL
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            let isCopy = NSEvent.modifierFlags.contains(.option)
            if dropOperation == .on, row >= 0, row < cachedItems.count, cachedItems[row].isFolderContainer {
                return isCopy ? .copy : .move
            }
            tableView.setDropRow(-1, dropOperation: .on)
            return isCopy ? .copy : .move
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            let pb = info.draggingPasteboard
            guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                  !urls.isEmpty else { return false }

            let destFolder: URL
            if dropOperation == .on, row >= 0, row < cachedItems.count, cachedItems[row].isFolderContainer {
                destFolder = cachedItems[row].url
            } else {
                destFolder = pane.currentURL
            }

            let isCopy = NSEvent.modifierFlags.contains(.option)
            Task {
                if isCopy {
                    _ = try? await appState.operationQueue.copyItems(urls, to: destFolder)
                } else {
                    _ = try? await appState.operationQueue.moveItems(urls, to: destFolder)
                }
                pane.reload()
                if appState.dualPaneEnabled { appState.inactivePane.reload() }
            }
            return true
        }

        // MARK: - Context Menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tableView else { return }

            let clicked = tableView.clickedRow
            if clicked >= 0 && !tableView.selectedRowIndexes.contains(clicked) {
                tableView.selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
            }
            appState.activeSide = side
            let selection = pane.selectedItems

            if !selection.isEmpty {
                menu.addItem(withTitle: "Open", action: #selector(ctxOpen), keyEquivalent: "").target = self
                if selection.count == 1, selection[0].isFolderContainer {
                    menu.addItem(withTitle: "Open in New Tab", action: #selector(ctxOpenNewTab), keyEquivalent: "").target = self
                    menu.addItem(withTitle: "Open in Other Pane", action: #selector(ctxOpenOtherPane), keyEquivalent: "").target = self
                    menu.addItem(withTitle: "Pin to Quick Access", action: #selector(ctxPinQuickAccess), keyEquivalent: "").target = self
                }
                menu.addItem(.separator())
                menu.addItem(withTitle: "Cut", action: #selector(ctxCut), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Copy", action: #selector(ctxCopy), keyEquivalent: "").target = self
                menu.addItem(withTitle: "Copy Path", action: #selector(ctxCopyPath), keyEquivalent: "").target = self
                menu.addItem(.separator())
                if selection.count == 1 {
                    menu.addItem(withTitle: "Rename (F2)", action: #selector(ctxRename), keyEquivalent: "").target = self
                } else {
                    menu.addItem(withTitle: "Batch Rename...", action: #selector(ctxBatchRename), keyEquivalent: "").target = self
                }
                menu.addItem(withTitle: "Move to Trash", action: #selector(ctxTrash), keyEquivalent: "").target = self
                menu.addItem(.separator())
                menu.addItem(withTitle: "Compress to ZIP", action: #selector(ctxCompress), keyEquivalent: "").target = self
                if selection.count == 1 && selection[0].fileExtension.lowercased() == "zip" {
                    menu.addItem(withTitle: "Extract Here", action: #selector(ctxExtract), keyEquivalent: "").target = self
                }
                menu.addItem(withTitle: "Properties (Cmd+I)", action: #selector(ctxProperties), keyEquivalent: "").target = self
                menu.addItem(.separator())
            }

            menu.addItem(withTitle: "Paste", action: #selector(ctxPaste), keyEquivalent: "").target = self

            let newMenu = NSMenu()
            newMenu.addItem(withTitle: "Folder", action: #selector(ctxNewFolder), keyEquivalent: "").target = self
            newMenu.addItem(withTitle: "Text Document (.txt)", action: #selector(ctxNewTextFile), keyEquivalent: "").target = self
            newMenu.addItem(withTitle: "Markdown (.md)", action: #selector(ctxNewMarkdownFile), keyEquivalent: "").target = self
            let newItem = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
            newItem.submenu = newMenu
            menu.addItem(newItem)

            menu.addItem(.separator())
            menu.addItem(withTitle: "Open in Terminal", action: #selector(ctxOpenTerminal), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Open in Editor", action: #selector(ctxOpenEditor), keyEquivalent: "").target = self
        }

        @objc private func ctxOpen() { appState.openSelection() }
        @objc private func ctxOpenNewTab() {
            if let first = pane.selectedItems.first { pane.openNewTab(at: first.url) }
        }
        @objc private func ctxOpenOtherPane() {
            if let first = pane.selectedItems.first {
                if !appState.dualPaneEnabled { appState.dualPaneEnabled = true }
                appState.inactivePane.navigate(to: first.url)
            }
        }
        @objc private func ctxPinQuickAccess() {
            if let first = pane.selectedItems.first {
                let pin = PinnedLocation(name: first.name, path: first.url.path, symbolName: "folder")
                if !appState.preferencesStore.preferences.pinnedLocations.contains(where: { $0.path == pin.path }) {
                    appState.preferencesStore.preferences.pinnedLocations.append(pin)
                }
            }
        }
        @objc private func ctxCut() { appState.cutSelection() }
        @objc private func ctxCopy() { appState.copySelection() }
        @objc private func ctxPaste() { appState.pasteIntoActivePane() }
        @objc private func ctxCopyPath() { appState.copySelectedPaths() }
        @objc private func ctxRename() { beginInlineRename() }
        @objc private func ctxBatchRename() { appState.showBatchRenameSheet = true }
        @objc private func ctxTrash() { appState.trashSelection() }
        @objc private func ctxCompress() { appState.compressSelection() }
        @objc private func ctxExtract() { appState.extractSelection() }
        @objc private func ctxProperties() { appState.showPropertiesForSelection() }
        @objc private func ctxNewFolder() { appState.createNewFolder() }
        @objc private func ctxNewTextFile() { appState.createNewFile(named: "New Text Document.txt") }
        @objc private func ctxNewMarkdownFile() { appState.createNewFile(named: "Untitled.md") }
        @objc private func ctxOpenTerminal() { appState.openInExternalTerminal() }
        @objc private func ctxOpenEditor() { appState.openInExternalEditor() }
    }
}

final class ExplorerNSTableView: NSTableView {
    weak var coordinator: ExplorerTableView.Coordinator?

    override func mouseDown(with event: NSEvent) {
        if let coord = coordinator {
            coord.appState.activeSide = coord.side
        }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard let coord = coordinator else {
            super.keyDown(with: event)
            return
        }
        coord.appState.activeSide = coord.side

        switch event.keyCode {
        case 36, 76: // Return renames (Finder); Option+Return Properties; archives are read-only so open
            if event.modifierFlags.contains(.option) {
                coord.appState.showPropertiesForSelection()
            } else if coord.pane.isInsideArchive {
                coord.appState.openSelection()
            } else {
                coord.beginInlineRename()
            }
        case 125 where event.modifierFlags.contains(.command), // Cmd+Down
             31 where event.modifierFlags.contains(.command): // Cmd+O
            coord.appState.openSelection()
        case 96: // F5 -> Copy to other pane
            coord.appState.copySelectionToOtherPane()
        case 97: // F6 -> Move to other pane
            coord.appState.moveSelectionToOtherPane()
        case 120: // F2 -> Rename (stem only)
            coord.beginInlineRename()
        case 51: // Backspace
            if event.modifierFlags.contains(.command) {
                coord.appState.trashSelection()
            } else {
                coord.appState.handleBackspace()
            }
        case 117: // Forward Delete
            if event.modifierFlags.contains(.shift) {
                coord.appState.permanentlyDeleteSelection()
            } else {
                coord.appState.trashSelection()
            }
        case 49: // Space -> QuickLook
            coord.onToggleQuickLook()
        case 53: // Escape
            coord.appState.clipboard.clearCutState()
        default:
            super.keyDown(with: event)
        }
    }
}

private final class NameTableCellView: NSTableCellView {
    let iconView = NSImageView()
    var representedURL: URL?

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown

        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingMiddle
        tf.font = NSFont.systemFont(ofSize: 12.5)
        tf.translatesAutoresizingMaskIntoConstraints = false
        self.textField = tf

        addSubview(iconView)
        addSubview(tf)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            tf.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            tf.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
