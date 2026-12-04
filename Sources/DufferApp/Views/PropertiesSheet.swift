import CryptoKit
import DufferCore
import SwiftUI

struct PropertiesSheet: View {
    let item: FileItem
    let onPermissionsChanged: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var folderSize: Int64?
    @State private var sha256Hex: String?
    @State private var md5Hex: String?
    @State private var isComputingHash = false

    @State private var ownerRead = false
    @State private var ownerWrite = false
    @State private var ownerExec = false
    @State private var groupRead = false
    @State private var groupWrite = false
    @State private var groupExec = false
    @State private var otherRead = false
    @State private var otherWrite = false
    @State private var otherExec = false
    @State private var permError: String?

    private let fs = FileSystemService()

    private static let byteFormatter: ByteCountFormatter = {
        let bf = ByteCountFormatter()
        bf.countStyle = .file
        return bf
    }()

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .medium
        return df
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                    .resizable()
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(item.localizedTypeDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()

            Divider()

            TabView {
                generalTab
                    .tabItem { Label("General", systemImage: "info.circle") }
                permissionsTab
                    .tabItem { Label("Permissions", systemImage: "lock.shield") }
                if !item.isFolderContainer {
                    checksumsTab
                        .tabItem { Label("Checksums", systemImage: "checkmark.seal") }
                }
            }
            .padding()
            .frame(height: 290)

            Divider()

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460)
        .onAppear {
            loadPermissions()
            if item.isFolderContainer {
                Task {
                    folderSize = await fs.calculateFolderSize(at: item.url)
                }
            }
        }
    }

    private var generalTab: some View {
        Form {
            LabeledContent("Location") {
                HStack {
                    Text(item.url.deletingLastPathComponent().path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.url.path, forType: .string)
                    }
                    .buttonStyle(.borderless)
                }
            }
            if item.isFolderContainer {
                LabeledContent("Size") {
                    if let folderSize {
                        Text(Self.byteFormatter.string(fromByteCount: folderSize))
                    } else {
                        Text("Calculating...")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let size = item.size {
                LabeledContent("Size") {
                    Text("\(Self.byteFormatter.string(fromByteCount: size)) (\(size) bytes)")
                }
            }
            if let created = item.dateCreated {
                LabeledContent("Created", value: Self.dateFormatter.string(from: created))
            }
            if let modified = item.dateModified {
                LabeledContent("Modified", value: Self.dateFormatter.string(from: modified))
            }
            LabeledContent("Permissions", value: item.formattedPermissions)
        }
        .formStyle(.grouped)
    }

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                GridRow {
                    Text("").frame(width: 70, alignment: .leading)
                    Text("Read").font(.caption.weight(.semibold))
                    Text("Write").font(.caption.weight(.semibold))
                    Text("Execute").font(.caption.weight(.semibold))
                }
                GridRow {
                    Text("Owner").font(.subheadline)
                    Toggle("", isOn: $ownerRead).labelsHidden()
                    Toggle("", isOn: $ownerWrite).labelsHidden()
                    Toggle("", isOn: $ownerExec).labelsHidden()
                }
                GridRow {
                    Text("Group").font(.subheadline)
                    Toggle("", isOn: $groupRead).labelsHidden()
                    Toggle("", isOn: $groupWrite).labelsHidden()
                    Toggle("", isOn: $groupExec).labelsHidden()
                }
                GridRow {
                    Text("Others").font(.subheadline)
                    Toggle("", isOn: $otherRead).labelsHidden()
                    Toggle("", isOn: $otherWrite).labelsHidden()
                    Toggle("", isOn: $otherExec).labelsHidden()
                }
            }
            .padding(.top, 8)

            if let permError {
                Text(permError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Spacer()

            HStack {
                Text("Octal: \(String(format: "%03o", computedMode))")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Apply Permissions") {
                    applyPermissions()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var checksumsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isComputingHash {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.75)
                    Text("Computing SHA-256 and MD5...")
                        .foregroundStyle(.secondary)
                }
            } else if let sha256Hex, let md5Hex {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SHA-256").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(sha256Hex)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("MD5").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(md5Hex)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
            } else {
                Text("Compute cryptographic hashes to verify file integrity.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Compute Checksums") {
                    computeHashes()
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var computedMode: Int {
        var mode = 0
        if ownerRead { mode |= 0o400 }
        if ownerWrite { mode |= 0o200 }
        if ownerExec { mode |= 0o100 }
        if groupRead { mode |= 0o040 }
        if groupWrite { mode |= 0o020 }
        if groupExec { mode |= 0o010 }
        if otherRead { mode |= 0o004 }
        if otherWrite { mode |= 0o002 }
        if otherExec { mode |= 0o001 }
        return mode
    }

    private func loadPermissions() {
        let mode = (item.posixPermissions ?? 0o644) & 0o777
        ownerRead = (mode & 0o400) != 0
        ownerWrite = (mode & 0o200) != 0
        ownerExec = (mode & 0o100) != 0
        groupRead = (mode & 0o040) != 0
        groupWrite = (mode & 0o020) != 0
        groupExec = (mode & 0o010) != 0
        otherRead = (mode & 0o004) != 0
        otherWrite = (mode & 0o002) != 0
        otherExec = (mode & 0o001) != 0
    }

    private func applyPermissions() {
        do {
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: computedMode)], ofItemAtPath: item.url.path)
            permError = nil
            onPermissionsChanged()
        } catch {
            permError = error.localizedDescription
        }
    }

    private func computeHashes() {
        isComputingHash = true
        let url = item.url
        Task.detached {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                await MainActor.run { isComputingHash = false }
                return
            }
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
            await MainActor.run {
                sha256Hex = sha
                md5Hex = md5
                isComputingHash = false
            }
        }
    }
}
