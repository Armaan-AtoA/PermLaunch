import SwiftUI
import GanMacroCore

struct SettingsView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section("Appearance & System Integration") {
                Toggle("Show Menu Bar Icon", isOn: $appState.showMenuBarIcon)
                Text("Adds a quick-access cube icon to the macOS menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Show Dock Icon", isOn: $appState.showDockIcon)
                    .disabled(!appState.showMenuBarIcon)
                if !appState.showMenuBarIcon {
                    Text("Enable \"Show Menu Bar Icon\" first if you want to hide the Dock icon.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Bluetooth & Detection") {
                Toggle("Auto-Reconnect to Last Paired Cube", isOn: Binding(
                    get: { appState.bluetooth.autoReconnect },
                    set: { appState.bluetooth.autoReconnect = $0 }
                ))

                HStack {
                    Text("Paired Cube")
                    Spacer()
                    Button("Forget Paired Cube") {
                        appState.bluetooth.forgetLastCube()
                    }
                }
            }

            Section("Permissions") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility (for Keystroke Simulation)")
                        Text(MacroActionExecutor.isAccessibilityTrusted(prompt: false)
                             ? "Granted"
                             : "Not granted — required for Simulate Keystroke actions")
                            .font(.caption)
                            .foregroundStyle(MacroActionExecutor.isAccessibilityTrusted(prompt: false) ? .green : .orange)
                    }
                    Spacer()
                    Button("Check / Request") {
                        _ = MacroActionExecutor.isAccessibilityTrusted(prompt: true)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 340)
    }
}
