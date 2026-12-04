import DufferCore
import SwiftUI

struct BatchRenameSheet: View {
    @ObservedObject var appState: AppStateViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var rule = BatchRenameRule()
    private let engine = BatchRenameEngine()

    private var targetItems: [FileItem] {
        let selected = appState.activePane.selectedItems
        return selected.isEmpty ? appState.activePane.displayedItems : selected
    }

    private var previewItems: [BatchRenamePreviewItem] {
        engine.preview(items: targetItems, rule: rule)
    }

    private var hasConflicts: Bool {
        previewItems.contains { $0.hasConflict }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Batch Rename (\(targetItems.count) items)")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            HStack(alignment: .top, spacing: 16) {
                // Controls
                Form {
                    Section("Find & Replace") {
                        TextField("Find", text: $rule.findText)
                        TextField("Replace with", text: $rule.replaceText)
                        Toggle("Use Regular Expression", isOn: $rule.useRegex)
                        Toggle("Case Sensitive", isOn: $rule.caseSensitive)
                    }

                    Section("Affixes & Case") {
                        TextField("Prefix", text: $rule.prefix)
                        TextField("Suffix", text: $rule.suffix)
                        Picker("Case", selection: $rule.caseMode) {
                            ForEach(RenameCaseMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        Toggle("Apply to Extension", isOn: $rule.applyToExtension)
                    }

                    Section("Sequential Numbering") {
                        Toggle("Append Number", isOn: $rule.includeNumbering)
                        if rule.includeNumbering {
                            Stepper("Start at: \(rule.startNumber)", value: $rule.startNumber, in: 0...10_000)
                            Stepper("Padding: \(rule.numberPadding) digits", value: $rule.numberPadding, in: 1...6)
                            TextField("Separator", text: $rule.numberSeparator)
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 280)

                // Live Preview Table
                VStack(alignment: .leading, spacing: 6) {
                    Text("Preview")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    List(previewItems) { entry in
                        HStack {
                            Text(entry.item.name)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                            Text(entry.newName)
                                .font(.system(size: 12, weight: entry.hasChanged ? .semibold : .regular))
                                .foregroundStyle(entry.hasConflict ? .red : (entry.hasChanged ? .primary : .secondary))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .listStyle(.bordered)
                }
                .padding(.vertical, 12)
                .padding(.trailing, 16)
            }
            .frame(height: 380)

            Divider()

            HStack {
                if hasConflicts {
                    Label("Duplicate or invalid target names detected", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                }
                Spacer()
                Button("Rename \(previewItems.filter(\.hasChanged).count) Item(s)") {
                    applyRename()
                }
                .buttonStyle(.borderedProminent)
                .disabled(hasConflicts || previewItems.allSatisfy { !$0.hasChanged })
            }
            .padding()
        }
        .frame(width: 720)
    }

    private func applyRename() {
        let changes = previewItems.filter { $0.hasChanged && !$0.hasConflict }
        Task {
            for entry in changes {
                _ = try? await appState.operationQueue.renameItem(at: entry.item.url, to: entry.newName)
            }
            appState.activePane.reload()
            dismiss()
        }
    }
}
