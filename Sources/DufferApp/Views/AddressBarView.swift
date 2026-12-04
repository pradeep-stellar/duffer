import DufferCore
import SwiftUI

struct AddressBarView: View {
    @ObservedObject var pane: PaneViewModel
    let editTrigger: UUID

    @State private var isEditing: Bool = false
    @State private var editText: String = ""
    @State private var suggestions: [FileItem] = []
    @FocusState private var isTextFieldFocused: Bool

    private let fs = FileSystemService()

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isEditing {
                editableBar
            } else {
                breadcrumbBar
            }
        }
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .textBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isEditing ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
                )
        )
        .onChange(of: editTrigger) { _, _ in
            enterEditMode()
        }
        .onChange(of: pane.currentURL) { _, _ in
            if isEditing {
                editText = pane.currentURL.path
            }
        }
    }

    private var breadcrumbBar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let segments = PathUtils.breadcrumbs(for: pane.currentURL)
                    ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                        Button {
                            pane.navigate(to: segment.url)
                        } label: {
                            Text(segment.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .cornerRadius(4)

                        if index < segments.count - 1 {
                            SiblingDropdownButton(parentURL: segment.url, includeHidden: pane.showHiddenFiles) { target in
                                pane.navigate(to: target)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
            }

            Spacer(minLength: 16)
                .contentShape(Rectangle())
                .onTapGesture {
                    enterEditMode()
                }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            enterEditMode()
        }
    }

    private var editableBar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)

                TextField("Enter path (e.g. ~/projects or /usr/local)...", text: $editText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($isTextFieldFocused)
                    .onSubmit {
                        commitPath()
                    }
                    .onChange(of: editText) { _, newValue in
                        updateSuggestions(for: newValue)
                    }
                    .onExitCommand {
                        isEditing = false
                        suggestions = []
                    }

                Button {
                    isEditing = false
                    suggestions = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
            }
            .frame(height: 28)

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions.prefix(8)) { item in
                        Button {
                            editText = item.url.path
                            commitPath()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(.blue)
                                    .font(.system(size: 11))
                                Text(item.name)
                                    .font(.system(size: 12))
                                Spacer()
                                Text(item.url.path)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
                .background(Color(nsColor: .windowBackgroundColor))
                .cornerRadius(6)
                .shadow(radius: 6)
                .zIndex(100)
            }
        }
    }

    private func enterEditMode() {
        editText = pane.currentURL.path
        isEditing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            isTextFieldFocused = true
        }
    }

    private func commitPath() {
        if let resolved = PathUtils.resolveUserPath(editText, relativeTo: pane.currentURL) {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    pane.navigate(to: resolved)
                } else {
                    NSWorkspace.shared.open(resolved)
                }
            }
        }
        isEditing = false
        suggestions = []
    }

    private func updateSuggestions(for raw: String) {
        guard let resolved = PathUtils.resolveUserPath(raw, relativeTo: pane.currentURL) else {
            suggestions = []
            return
        }
        let parent: URL
        let prefix: String
        if raw.hasSuffix("/") {
            parent = resolved
            prefix = ""
        } else {
            parent = resolved.deletingLastPathComponent()
            prefix = resolved.lastPathComponent.lowercased()
        }
        let dirs = fs.listSubdirectories(at: parent, includeHidden: pane.showHiddenFiles)
        if prefix.isEmpty {
            suggestions = Array(dirs.prefix(8))
        } else {
            suggestions = dirs.filter { $0.name.lowercased().hasPrefix(prefix) }
        }
    }
}

private struct SiblingDropdownButton: View {
    let parentURL: URL
    let includeHidden: Bool
    let onSelect: (URL) -> Void

    private let fs = FileSystemService()

    var body: some View {
        Menu {
            let subdirs = fs.listSubdirectories(at: parentURL, includeHidden: includeHidden)
            if subdirs.isEmpty {
                Text("No subfolders")
            } else {
                ForEach(subdirs.prefix(40)) { dir in
                    Button(dir.name) {
                        onSelect(dir.url)
                    }
                }
            }
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 20)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
