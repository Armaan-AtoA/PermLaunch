import SwiftUI
import GanMacroCore

@main
struct GanMacroApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("PermLaunch") {
            MainWindowView(appState: appDelegate.appState)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add Macro…") {
                    appDelegate.appState.openAddMacro()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandMenu("Cube") {
                Button("Scan for Cubes") {
                    appDelegate.appState.bluetooth.startScanning()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Disconnect Cube") {
                    appDelegate.appState.bluetooth.disconnect()
                }
                .disabled(!appDelegate.appState.bluetooth.connectionState.isConnected)

                Divider()

                Button("Confirm Calibration") {
                    appDelegate.appState.bluetooth.confirmCalibration()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!appDelegate.appState.bluetooth.connectionState.isConnected || appDelegate.appState.bluetooth.isCalibrated)

                Button(appDelegate.appState.detector.isArmed ? "Pause Detection" : "Arm Detection") {
                    appDelegate.appState.detector.isArmed.toggle()
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!appDelegate.appState.bluetooth.connectionState.isConnected || !appDelegate.appState.bluetooth.isCalibrated)
            }
        }

        Settings {
            SettingsView(appState: appDelegate.appState)
        }
    }
}
