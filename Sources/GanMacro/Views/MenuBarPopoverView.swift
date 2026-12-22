import SwiftUI
import AppKit
import GanMacroCore

@MainActor
final class MenuBarPopoverUIState: ObservableObject {
    @Published var manualMAC: String = ""
    @Published var showPreferences: Bool = false
}

struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    let onOpenMainWindow: () -> Void
    let onAddMacro: () -> Void
    let onEditMacro: (CubeMacro) -> Void

    @StateObject private var uiState = MenuBarPopoverUIState()

    private var bt: GanCubeBluetoothManager { appState.bluetooth }
    private var detector: MacroDetector { appState.detector }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    connectionSection

                    if bt.connectionState.isConnected && !bt.isCalibrated {
                        calibrationCard
                    }

                    if bt.connectionState.isConnected && bt.isCalibrated {
                        armedSection
                    }

                    macrosSection

                    if uiState.showPreferences {
                        preferencesSection
                    }
                }
                .padding(12)
            }

            Divider()
            footerBar
        }
        .frame(width: 360, height: 520)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "cube.fill")
                .font(.title2)
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("PermLaunch")
                    .font(.headline)
                Text(bt.connectionState.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let battery = bt.batteryLevel, bt.connectionState.isConnected {
                Label("\(battery)%", systemImage: batteryIcon(for: battery))
                    .font(.caption)
                    .foregroundStyle(battery <= 15 ? .red : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var statusColor: Color {
        if !bt.connectionState.isConnected { return .secondary }
        if !bt.isCalibrated { return .orange }
        return detector.isArmed ? .green : .yellow
    }

    private func batteryIcon(for level: Int) -> String {
        switch level {
        case 76...100: return "battery.100"
        case 51...75: return "battery.75"
        case 26...50: return "battery.50"
        case 11...25: return "battery.25"
        default: return "battery.0"
        }
    }

    // MARK: - Connection

    @ViewBuilder
    private var connectionSection: some View {
        switch bt.connectionState {
        case .bluetoothUnavailable(let reason):
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.subheadline)
                    Button("Retry Scan") { bt.startScanning() }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .disconnected, .scanning:
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(bt.connectionState == .scanning ? "Scanning for GAN cubes…" : "Not Connected")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if bt.connectionState == .scanning {
                            ProgressView()
                                .scaleEffect(0.65)
                            Button("Stop") { bt.stopScanning() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        } else {
                            Button("Scan") { bt.startScanning() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }

                    if bt.discoveredCubes.isEmpty {
                        Text("Turn a face on your GAN 356 i Carry E to wake it up.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(bt.discoveredCubes) { cube in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(cube.name)
                                        .font(.subheadline)
                                    if let mac = cube.macAddress {
                                        Text(mac)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text("\(cube.rssi) dBm")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Button("Connect") {
                                    bt.connect(to: cube)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .connecting(let name):
            GroupBox {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.75)
                    Text("Connecting to \(name)…")
                        .font(.subheadline)
                    Spacer()
                    Button("Cancel") { bt.disconnect() }
                        .controlSize(.small)
                }
            }

        case .needsMACAddress(let name):
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text("MAC Address Required for \(name)")
                        .font(.subheadline.weight(.medium))
                    Text("macOS did not expose the cube's MAC in the BLE advertisement. Enter it below (e.g. AB:CD:EF:12:34:56) to decrypt packets:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("XX:XX:XX:XX:XX:XX", text: $uiState.manualMAC)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    HStack {
                        Button("Cancel") { bt.disconnect() }
                            .controlSize(.small)
                        Spacer()
                        Button("Connect") {
                            bt.submitManualMAC(uiState.manualMAC)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(GanCubeDefinitions.salt(fromMAC: uiState.manualMAC) == nil)
                    }
                }
            }

        case .connected:
            HStack {
                if bt.isCalibrated {
                    Label("Calibrated (\(bt.calibrationDescription))", systemImage: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Label("Calibration Required", systemImage: "scope")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                if bt.isCalibrated {
                    Button("Recalibrate") { bt.resetCalibration() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
                Button("Disconnect") { bt.disconnect() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Calibration

    private var calibrationCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label("Calibrate on Connect", systemImage: "cube.transparent")
                    .font(.subheadline.weight(.semibold))

                Text("Hold the cube however you like. Turn your Right face once, then your Top face once.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Image(systemName: bt.calibrationStep == .waitingForRightTurn ? "circle.inset.filled" : "checkmark.circle.fill")
                        .foregroundStyle(bt.calibrationStep == .waitingForRightTurn ? Color.accentColor : Color.green)
                    Text("1. Turn Right face")
                        .font(.caption.weight(bt.calibrationStep == .waitingForRightTurn ? .semibold : .regular))
                }

                HStack(spacing: 8) {
                    Image(systemName: bt.calibrationStep == .waitingForTopTurn ? "circle.inset.filled" : "circle")
                        .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? Color.accentColor : Color.secondary)
                    Text("2. Turn Top face")
                        .font(.caption.weight(bt.calibrationStep == .waitingForTopTurn ? .semibold : .regular))
                        .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? .primary : .secondary)
                }

                HStack {
                    Spacer()
                    Button("Confirm Manually") {
                        bt.confirmCalibration()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Armed / Detection

    private var armedSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { detector.isArmed },
                    set: { detector.isArmed = $0 }
                )) {
                    HStack {
                        Image(systemName: detector.isArmed ? "bolt.fill" : "pause.circle.fill")
                            .foregroundStyle(detector.isArmed ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(detector.isArmed ? "Detection Armed" : "Detection Paused")
                                .font(.subheadline.weight(.medium))
                            Text(detector.isArmed
                                 ? "Evaluates sequence after 2s idle gap"
                                 : "Paused — safe to scramble or solve")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)

                if !detector.liveBuffer.isEmpty {
                    HStack(spacing: 4) {
                        Text("Buffer:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(detector.liveBuffer.joined(separator: " "))
                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        Button("Clear") { detector.clearBuffer() }
                            .buttonStyle(.link)
                            .font(.caption2)
                    }
                    .padding(6)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                } else if let seq = detector.lastEvaluatedSequence, let matched = detector.lastDidMatch {
                    HStack(spacing: 4) {
                        Image(systemName: matched ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(matched ? .green : .secondary)
                            .font(.caption2)
                        if matched, let name = detector.lastMatchedMacroName {
                            Text("Triggered \"\(name)\" (\(seq.joined(separator: " ")))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("No match for \(seq.joined(separator: " "))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Macros List

    private var macrosSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Saved Macros (\(appState.store.macros.count))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    onAddMacro()
                } label: {
                    Label("Add Macro", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if appState.store.macros.isEmpty {
                GroupBox {
                    Text("No macros yet. Click \"Add Macro\" to record a cube algorithm and assign an action.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(appState.store.macros) { macro in
                    GroupBox {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: macro.action.systemImageName)
                                .foregroundStyle(macro.isEnabled ? Color.accentColor : Color.secondary)
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(macro.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(macro.isEnabled ? .primary : .secondary)
                                    Spacer()
                                }
                                Text(macro.algorithmDisplay)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.primary)
                                Text(macro.actionsSummary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            VStack(spacing: 4) {
                                HStack(spacing: 4) {
                                    Button {
                                        onEditMacro(macro)
                                    } label: {
                                        Image(systemName: "pencil")
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Edit Macro")

                                    Button {
                                        appState.store.delete(id: macro.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Delete Macro")
                                }

                                Toggle("", isOn: Binding(
                                    get: { macro.isEnabled },
                                    set: { _ in appState.store.toggleEnabled(id: macro.id) }
                                ))
                                .labelsHidden()
                                .controlSize(.mini)
                                .toggleStyle(.switch)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Preferences

    private var preferencesSection: some View {
        GroupBox("Preferences") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Show Dock Icon", isOn: $appState.showDockIcon)
                    .font(.subheadline)
                Toggle("Auto-Reconnect to Last Cube", isOn: Binding(
                    get: { appState.bluetooth.autoReconnect },
                    set: { appState.bluetooth.autoReconnect = $0 }
                ))
                    .font(.subheadline)
                HStack {
                    Button("Forget Paired Cube") {
                        bt.forgetLastCube()
                    }
                    .controlSize(.small)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Button {
                onOpenMainWindow()
            } label: {
                Label("Open Window", systemImage: "macwindow")
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Spacer()

            Button {
                uiState.showPreferences.toggle()
            } label: {
                Label("Quick Prefs", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
