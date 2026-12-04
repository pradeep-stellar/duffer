import DufferCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferencesStore: PreferencesStore

    var body: some View {
        TabView {
            Form {
                Section("Windows Explorer Behavior") {
                    Toggle("Keep folders on top when sorting", isOn: $preferencesStore.preferences.foldersFirst)
                    Toggle("Always show file extensions", isOn: $preferencesStore.preferences.showFileExtensions)
                    Toggle("Show hidden files (dotfiles)", isOn: $preferencesStore.preferences.showHiddenFiles)
                    Picker("Backspace key action", selection: $preferencesStore.preferences.backspaceBehavior) {
                        ForEach(BackspaceBehavior.allCases, id: \.self) { behavior in
                            Text(behavior.rawValue).tag(behavior)
                        }
                    }
                }

                Section("Appearance") {
                    Picker("Default View Mode", selection: $preferencesStore.preferences.defaultViewMode) {
                        Text("Details").tag(ViewMode.details)
                        Text("Compact List").tag(ViewMode.list)
                        Text("Grid").tag(ViewMode.grid)
                    }
                    Slider(value: $preferencesStore.preferences.gridIconSize, in: 48...128, step: 8) {
                        Text("Grid Icon Size (\(Int(preferencesStore.preferences.gridIconSize)) px)")
                    }
                    Toggle("Show Status Bar", isOn: $preferencesStore.preferences.showStatusBar)
                }
            }
            .formStyle(.grouped)
            .tabItem {
                Label("General", systemImage: "gearshape")
            }

            Form {
                Section("External Tools") {
                    TextField("External Editor CLI (e.g. code, zed, subl)", text: $preferencesStore.preferences.externalEditorCommand)
                    TextField("External Terminal App", text: $preferencesStore.preferences.externalTerminalApp)
                }
            }
            .formStyle(.grouped)
            .tabItem {
                Label("Integrations", systemImage: "terminal")
            }
        }
        .frame(width: 480, height: 340)
    }
}
