# Duffer v0.2 — Power-User & Explorer Feature Expansion

## Goal Description

Expand **Duffer** with 5 high-impact feature packs from Windows Explorer, Total Commander, Directory Opus, and modern developer file managers:

1. **Undo / Redo Stack (`Cmd+Z` / `Cmd+Shift+Z`) + Properties & Checksum Dialog (`Alt+Enter` / `Cmd+I`)**
2. **Inline ZIP Archive Browsing + Compress / Extract**
3. **Git Status Column & Branch Badge**
4. **Dual-Pane Power Tools (`F5` Copy, `F6` Move, Folder Compare/Diff)**
5. **Per-Folder View Memory, Group By, & Tab Pinning / Context Menu**

---

## Proposed Changes

### 1. Undo/Redo Stack & Properties Inspector

#### [NEW] [UndoHistoryManager.swift](file:///Users/pradeep/projects/duffer/Sources/DufferCore/Services/UndoHistoryManager.swift)
`@MainActor` observable stack recording reversible `FileUndoAction` entries:
- `.rename(oldURL: URL, newURL: URL)` → reverses by renaming back
- `.move(moves: [(from: URL, to: URL)])` → reverses by moving back
- `.create(urls: [URL])` → reverses by moving created items to Trash
- `.trash(items: [(originalURL: URL, trashedURL: URL)])` → reverses by moving from Trash back to `originalURL`
Exposes `canUndo`, `canRedo`, `undoDescription`, `undo()`, and `redo()`.

#### [NEW] [PropertiesSheet.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/Views/PropertiesSheet.swift)
Triggered via `Cmd+I` or `Alt+Enter` or Context Menu → **Properties**:
- **General**: Icon, name, kind, size (async folder size calculation for directories), created/modified dates, full POSIX path with Copy button.
- **Permissions**: Interactive Owner / Group / Others (`Read`, `Write`, `Execute`) checkboxes that apply `chmod` via `FileManager.setAttributes([.posixPermissions: ...])`.
- **Checksums**: On-demand SHA-256 and MD5 computation using `CryptoKit` (`SHA256`, `Insecure.MD5`) with one-click copy.

---

### 2. Inline ZIP Archive Browsing & Compress/Extract

#### [NEW] [ArchiveService.swift](file:///Users/pradeep/projects/duffer/Sources/DufferCore/Services/ArchiveService.swift)
Zero-dependency archive service using macOS's built-in `/usr/bin/zipinfo`, `/usr/bin/unzip`, and `/usr/bin/ditto`:
- `listEntries(in archiveURL: URL, subpath: String)` → parses `zipinfo -l` into virtual `FileItem` entries for the requested folder depth inside the `.zip`.
- `extractEntry(from archiveURL: URL, entryPath: String, to destination: URL)` → extracts a single file to a temp folder for QuickLook / Preview / Open.
- `extractAll(archiveURL: URL, to destinationFolder: URL)` → runs `unzip -o` asynchronously.
- `compress(urls: [URL], to archiveURL: URL)` → runs `ditto -c -k --sequesterRsrc --keepParent` (or `zip -r`) to create a clean `.zip`.

#### [MODIFY] [PaneViewModel.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/ViewModels/PaneViewModel.swift)
- Add `archiveContext: (archiveURL: URL, internalPath: String)?`.
- Double-clicking or pressing `Enter` on a `.zip` file enters virtual archive browsing mode; `Back` / `Up` / `Backspace` exits back to the parent folder.

---

### 3. Git Status Integration

#### [NEW] [GitStatusService.swift](file:///Users/pradeep/projects/duffer/Sources/DufferCore/Services/GitStatusService.swift)
- Detects if a folder is inside a Git repository (`git rev-parse --show-toplevel` + `--abbrev-ref HEAD`).
- Runs `git status --porcelain=v1 -z` in the background and maps relative paths to `GitFileStatus` (`.modified`, `.added`, `.deleted`, `.untracked`, `.renamed`, `.ignored`).

#### [MODIFY] [ExplorerTableView.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/Bridges/ExplorerTableView.swift) & [MainWindowView.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/Views/MainWindowView.swift)
- Add a **Git** column in `ExplorerTableView` displaying color-coded badges (`M`, `A`, `?`, `D`).
- Display the active Git branch pill (e.g., `git:main`) in `StatusBarView` when browsing a repo.

---

### 4. Dual-Pane Power Tools (`F5` / `F6` & Folder Compare)

#### [NEW] [FolderCompareService.swift](file:///Users/pradeep/projects/duffer/Sources/DufferCore/Services/FolderCompareService.swift)
Compares `leftItems` vs `rightItems` by filename, size, and modification date, producing `[URL: CompareResult]` (`.onlyHere`, `.newer`, `.older`, `.identical`).

#### [MODIFY] [AppStateViewModel.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/ViewModels/AppStateViewModel.swift)
- `copySelectionToOtherPane()` (`F5` when dual-pane is active).
- `moveSelectionToOtherPane()` (`F6` when dual-pane is active).
- `toggleCompareFolders()` — highlights differences in both panes (green = unique, amber = newer) so users can spot drift at a glance.

---

### 5. Per-Folder View Memory, Group By & Tab Pinning

#### [MODIFY] [PreferencesStore.swift](file:///Users/pradeep/projects/duffer/Sources/DufferCore/Services/PreferencesStore.swift)
- Add `FolderViewPreference(viewMode: ViewMode, sortColumn: SortColumn, sortAscending: Bool, groupBy: GroupByMode)` stored in `folderPreferences: [String: FolderViewPreference]`.
- Add `visibleColumns: Set<String>` so users can toggle Details columns on/off from the column header context menu.

#### [MODIFY] [PaneView.swift](file:///Users/pradeep/projects/duffer/Sources/DufferApp/Views/PaneView.swift)
- **Tab Context Menu**: *Pin / Unpin Tab*, *Duplicate Tab*, *Close Other Tabs*, *Close Tabs to Right* (pinned tabs show a pin icon and cannot be accidentally closed with `Cmd+W`).
- **Group By Picker**: `None`, `Type`, `Date Modified`, `First Letter`.

---

## Verification Plan

### Automated Tests (`DufferCoreTests`)
Extend [DufferCoreTests.swift](file:///Users/pradeep/projects/duffer/Tests/DufferCoreTests/DufferCoreTests.swift) and run:
```bash
swift test
```
New test cases:
1. **`UndoHistoryManagerTests`**: Undo/Redo rename, move, create, and trash operations on temp files.
2. **`ArchiveServiceTests`**: Compress temp files to `.zip`, list entries inside the `.zip`, and extract them.
3. **`GitStatusServiceTests`**: Parse `--porcelain=v1 -z` output into `GitFileStatus` values.
4. **`FolderCompareServiceTests`**: Verify `.onlyHere`, `.newer`, `.older`, and `.identical` diff classification.

### Manual Verification
1. Press `Cmd+I` on a file → verify **Properties** dialog shows size, permissions checkboxes, and computes SHA-256/MD5.
2. Rename/move/trash a file, then press `Cmd+Z` and `Cmd+Shift+Z` to verify Undo/Redo.
3. Double-click a `.zip` file to browse its contents inline; right-click files → **Compress to ZIP**.
4. Open a Git repository folder → verify branch badge in status bar and `M`/`?` badges in Git column.
5. Enable Dual Pane (`Cmd+\`), select a file, press `F5` (copy) / `F6` (move), and click **Compare** to highlight differences.
