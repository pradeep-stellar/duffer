import Foundation
import SwiftUI

struct TerminalDrawerView: View {
    let workingDirectory: URL
    let onClose: () -> Void

    @State private var commandInput: String = ""
    @State private var outputLog: String = ""
    @State private var isRunning: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Terminal — \(workingDirectory.path)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Button("Clear") { outputLog = "" }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    Text(outputLog.isEmpty ? "Run shell commands in \(workingDirectory.path)..." : outputLog)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(outputLog.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .textSelection(.enabled)
                        .id("bottom")
                }
                .onChange(of: outputLog) { _, _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))

            Divider()

            HStack(spacing: 6) {
                Text("$")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                TextField("Enter zsh command...", text: $commandInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .onSubmit {
                        runCommand()
                    }
                if isRunning {
                    ProgressView()
                        .scaleEffect(0.6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(height: 190)
    }

    private func runCommand() {
        let cmd = commandInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, !isRunning else { return }
        commandInput = ""
        outputLog += "\n$ \(cmd)\n"
        isRunning = true

        let cwd = workingDirectory
        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", cmd]
            process.currentDirectoryURL = cwd

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(data: data, encoding: .utf8) ?? ""
                await MainActor.run {
                    if !text.isEmpty { outputLog += text }
                    isRunning = false
                }
            } catch {
                await MainActor.run {
                    outputLog += "Error: \(error.localizedDescription)\n"
                    isRunning = false
                }
            }
        }
    }
}
