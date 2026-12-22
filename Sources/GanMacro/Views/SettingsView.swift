import SwiftUI
import AppKit
import GanMacroCore

@MainActor
final class SettingsUIModel: ObservableObject {
    @Published var accessibilityGranted: Bool = MacroActionExecutor.isAccessibilityTrusted(prompt: false)

    func refreshAccessibility() {
        accessibilityGranted = MacroActionExecutor.isAccessibilityTrusted(prompt: false)
    }
}

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @StateObject private var uiModel = SettingsUIModel()

    var body: some View {
        Form {
            Section("Appearance & System Integration") {
                Picker("Theme", selection: $appState.appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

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

            Section("Bluetooth & Calibration") {
                Toggle("Require Calibration Popup on Connect", isOn: $appState.requireCalibrationPopup)
                Text("Shows a full-window prompt to turn your Right and Top faces whenever a cube connects.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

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
                        Text("Accessibility (for Keystroke & Text Simulation)")
                        Text(uiModel.accessibilityGranted
                             ? "Granted"
                             : "Not granted — required for Type Text and Keystroke actions")
                            .font(.caption)
                            .foregroundStyle(uiModel.accessibilityGranted ? .green : .orange)
                    }
                    Spacer()
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Button("Refresh") {
                        uiModel.refreshAccessibility()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 370)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onAppear {
            uiModel.refreshAccessibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            uiModel.refreshAccessibility()
        }
    }
}
