<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Duffer app icon">
</p>

# Duffer

A fast, keyboard-driven file manager for macOS, written in Swift and SwiftUI.

Duffer has tabs, dual-pane browsing with folder compare, a preview pane for most common file types, batch rename, undo/redo, a command palette, an embedded terminal drawer, and Git status in folders that are repositories.

## Features

- **Tabs and navigation:** tabs with pinning, reopen closed tab, back/forward, address bar, pinned locations.
- **Dual pane:** `F5` copies and `F6` moves the selection to the other pane. Compare highlights files that differ.
- **Previews:** Markdown and HTML rendered, syntax-coloured source, CSV/TSV as tables, fonts, ZIP and TAR listings, images with EXIF, PDFs, audio and video with metadata, hex dump for binary files, and macOS Quick Look for everything else.
- **Thumbnails:** Quick Look thumbnails in the grid, details and list views.
- **Archives:** browse ZIP files like folders, compress selections to ZIP, extract archives.
- **Git:** status column (`M`, `A`, `D`, `R`, `?`, `!`) and branch in the status bar.
- **Editing:** cut, copy, paste, rename, batch rename with regex and numbering, undo/redo for renames, moves, new items and trash.
- **Properties:** size, dates, path, POSIX permissions, SHA-256 and MD5 checksums.
- **Search:** filter with `ext:`, `kind:`, `size:>`, `size:<` operators.
- **Command palette:** `⌘K`, with arrow-key navigation.

Press `⌘K` for the command palette, or open **Help → Duffer Help** for the full keyboard shortcut list.

## Requirements

- macOS 14 or later
- Swift 6 toolchain
- The build scripts use the SDK and macro plugins from **Swift Playground.app** (`/Applications/Swift Playground.app`). Install it, or edit the paths at the top of the `Makefile` and `scripts/bundle.sh`.

## Build and run

Common tasks are in the `Makefile`. Run `make` or `make help` to list them.

| Command | What it does |
|---|---|
| `make build` | Debug build of the app and core library |
| `make release` | Release build |
| `make test` | Run the `DufferCore` test suite |
| `make run` | Build and launch the debug binary |
| `make app` | Package `build/Duffer.app` (release build with help book and icon) |
| `make open` | Package and open `build/Duffer.app` |
| `make icon` | Regenerate `Resources/AppIcon.icns` from `scripts/make_icon.swift` |
| `make resolve` | Resolve package dependencies |
| `make clean` | Remove `.build/` and `build/` |

Tests use the default toolchain. The Swift Playground SDK overrides break the `Testing` module, so `make test` does not pass them.

## Project layout

```
Sources/
  DufferCore/     Models and services with no UI: file operations, archives,
                  Git status, search, undo, Markdown and syntax parsing
  DufferApp/      SwiftUI and AppKit UI: windows, panes, preview views,
                  table bridge, command palette, app commands
Tests/            DufferCoreTests (Swift Testing)
Help/             Apple Help Book sources (bundled into the app)
Resources/        App icon (AppIcon.icns, AppIcon.png for this README)
scripts/          bundle.sh (packages the .app), make_icon.swift (draws the icon)
.github/workflows CI: builds and tests on macOS
```

## Continuous integration

`.github/workflows/build.yml` runs `swift build` and `swift test` on `macos-latest` for every push to `main` and every pull request.

## Notes

- The app is not signed or notarised. Running `build/Duffer.app` from Finder may need **right-click → Open** the first time.
- Help Viewer may not find the help book until the app is copied to `/Applications` and launched once.
- The embedded terminal and external editor features run commands on your machine. Use them knowingly.
