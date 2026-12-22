import SwiftUI
import AppKit
import GanMacroCore

@MainActor
final class MainWindowUIState: ObservableObject {
    @Published var manualMAC: String = ""
    @Published var searchText: String = ""
    @Published var showSidebar: Bool = true
}

struct MainWindowView: View {
    @ObservedObject var appState: AppState
    @StateObject private var uiState = MainWindowUIState()

    private var bt: GanCubeBluetoothManager { appState.bluetooth }
    private var detector: MacroDetector { appState.detector }

    private var filteredMacros: [CubeMacro] {
        let query = uiState.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return appState.store.macros }
        return appState.store.macros.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.algorithmDisplay.localizedCaseInsensitiveContains(query)
                || $0.actionsSummary.localizedCaseInsensitiveContains(query)
        }
    }

    private var showMandatoryCalibrationOverlay: Bool {
        bt.connectionState.isConnected && !bt.isCalibrated && appState.requireCalibrationPopup
    }

    var body: some View {
        HStack(spacing: 0) {
            if uiState.showSidebar {
                sidebarContent
                    .frame(width: 300)
                    .background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .frame(minWidth: 760, minHeight: 520)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    uiState.showSidebar.toggle()
                } label: {
                    Label("Toggle Sidebar", systemImage: "sidebar.left")
                }
                .help("Show or hide the sidebar")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if bt.connectionState.isConnected && bt.isCalibrated {
                    Toggle(isOn: Binding(
                        get: { detector.isArmed },
                        set: { detector.isArmed = $0 }
                    )) {
                        Label(
                            detector.isArmed ? "Armed" : "Paused",
                            systemImage: detector.isArmed ? "bolt.fill" : "pause.circle"
                        )
                    }
                    .toggleStyle(.button)
                    .tint(detector.isArmed ? .green : .secondary)
                    .help(detector.isArmed ? "Detection Armed (Cmd+P to pause)" : "Detection Paused (Cmd+P to arm)")
                }

                Button {
                    appState.cycleAppearance()
                } label: {
                    Label(appState.appearanceMode.rawValue, systemImage: appState.appearanceMode.systemImageName)
                }
                .help("Theme: \(appState.appearanceMode.rawValue) (click to switch System / Light / Dark)")

                Button {
                    appState.openAddMacro()
                } label: {
                    Label("Add Macro", systemImage: "plus")
                }
                .help("Add a new cube macro (Cmd+N)")
            }
        }
        .sheet(isPresented: Binding(
            get: { appState.isMacroEditorPresented && !showMandatoryCalibrationOverlay },
            set: { if !$0 { appState.closeMacroEditor() } }
        )) {
            MacroEditorView(
                appState: appState,
                editingMacro: appState.editingMacro,
                onDismiss: { appState.closeMacroEditor() }
            )
        }
        .sheet(isPresented: Binding(
            get: { showMandatoryCalibrationOverlay },
            set: { _ in }
        )) {
            mandatoryCalibrationPopup
                .interactiveDismissDisabled(true)
        }
    }

    // MARK: - Sidebar (Connection & Calibration)

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    cubeStatusHeader
                    connectionPanel

                    if bt.connectionState.isConnected && !bt.isCalibrated {
                        calibrationCard
                    }

                    if let error = bt.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !bt.connectionLog.isEmpty && !bt.connectionState.isConnected {
                        GroupBox("BLE Log") {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(bt.connectionLog.suffix(6).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(14)
            }

            Divider()

            HStack {
                if appState.showMenuBarIcon {
                    Label("In Menu Bar", systemImage: "menubar.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove") {
                        appState.showMenuBarIcon = false
                    }
                    .controlSize(.small)
                } else {
                    Button {
                        appState.showMenuBarIcon = true
                    } label: {
                        Label("Add to Menu Bar", systemImage: "menubar.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(12)
        }
    }

    private var cubeStatusHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "cube.fill")
                .font(.title)
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(bt.hardwareName ?? "Smartcube")
                    .font(.headline)
                Text(bt.connectionState.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let battery = bt.batteryLevel, bt.connectionState.isConnected {
                Label("\(battery)%", systemImage: batteryIcon(for: battery))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(battery <= 15 ? .red : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
            }
        }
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

    @ViewBuilder
    private var connectionPanel: some View {
        switch bt.connectionState {
        case .bluetoothUnavailable(let reason):
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.subheadline)
                    Button("Retry Scan") { bt.startScanning() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .disconnected, .scanning:
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(bt.connectionState == .scanning ? "Scanning Nearby…" : "Connect Cube")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if bt.connectionState == .scanning {
                            ProgressView().scaleEffect(0.65)
                            Button("Stop") { bt.stopScanning() }
                                .controlSize(.small)
                        } else {
                            Button("Scan") { bt.startScanning() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }

                    if bt.discoveredCubes.isEmpty {
                        Text("Turn any face on your GAN cube to wake it up. Supports Gen2, Gen3, and Gen4 cubes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(bt.discoveredCubes) { cube in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cube.name)
                                        .font(.subheadline.weight(.medium))
                                    HStack(spacing: 6) {
                                        if let mac = cube.macAddress {
                                            Text(mac)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                        }
                                        Text("\(cube.rssi) dBm")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer()
                                Button("Connect") {
                                    bt.connect(to: cube)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 3)
                        }
                    }

                    Divider()

                    Toggle("Show all nearby BLE devices", isOn: Binding(
                        get: { bt.showAllBLEDevices },
                        set: { bt.showAllBLEDevices = $0 }
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                        .font(.subheadline.weight(.semibold))
                    Text("macOS hid the cube's MAC from the advertisement packet. Enter it once below (e.g. AB:CD:EF:12:34:56) to decrypt BLE payloads:")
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
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    if bt.isCalibrated {
                        Label("Calibrated (\(bt.calibrationDescription))", systemImage: "checkmark.seal.fill")
                            .font(.subheadline)
                            .foregroundStyle(.green)
                    } else {
                        Label("Calibration Required", systemImage: "scope")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }

                    HStack {
                        if bt.isCalibrated {
                            Button("Recalibrate") { bt.resetCalibration() }
                                .controlSize(.small)
                        }
                        Spacer()
                        Button("Disconnect") { bt.disconnect() }
                            .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var calibrationCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label("Calibrate on Connect", systemImage: "cube.transparent")
                    .font(.subheadline.weight(.semibold))

                Text("Hold the cube however you like. Turn your Right face once, then your Top face once to set your orientation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: bt.calibrationStep == .waitingForRightTurn ? "circle.inset.filled" : "checkmark.circle.fill")
                            .foregroundStyle(bt.calibrationStep == .waitingForRightTurn ? Color.accentColor : Color.green)
                        Text("1. Turn the Right face once")
                            .font(.subheadline.weight(bt.calibrationStep == .waitingForRightTurn ? .semibold : .regular))
                    }

                    HStack(spacing: 8) {
                        Image(systemName: bt.calibrationStep == .waitingForTopTurn ? "circle.inset.filled" : "circle")
                            .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? Color.accentColor : Color.secondary)
                        Text("2. Turn the Top face once")
                            .font(.subheadline.weight(bt.calibrationStep == .waitingForTopTurn ? .semibold : .regular))
                            .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? .primary : .secondary)
                    }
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

    // MARK: - Detail (Live Buffer + Saved Macros)

    private var detailContent: some View {
        VStack(spacing: 0) {
            liveActivityBanner
            Divider()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Saved Macros (\(appState.store.macros.count))")
                        .font(.title3.weight(.semibold))
                    Spacer()
                    TextField("Search macros…", text: $uiState.searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }

                if filteredMacros.isEmpty {
                    emptyMacrosView
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredMacros) { macro in
                                macroRow(macro)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private var liveActivityBanner: some View {
        HStack(spacing: 12) {
            if !bt.connectionState.isConnected {
                Label("Connect a GAN cube in the sidebar to start detecting algorithms.", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if !bt.isCalibrated {
                Label("Confirm cube calibration in the sidebar before detection begins.", systemImage: "scope")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            } else if !detector.isArmed {
                Label("Detection is paused — safe to scramble or solve the cube.", systemImage: "pause.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if !detector.liveBuffer.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.65)
                    Text("Buffer:")
                        .font(.subheadline.weight(.medium))
                    Text(detector.liveBuffer.joined(separator: " "))
                        .font(.system(.title3, design: .monospaced).weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Text("Evaluates after 2s idle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Clear") { detector.clearBuffer() }
                        .controlSize(.small)
                }
            } else if let seq = detector.lastEvaluatedSequence, let matched = detector.lastDidMatch {
                HStack(spacing: 6) {
                    Image(systemName: matched ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(matched ? .green : .secondary)
                    if matched, let name = detector.lastMatchedMacroName {
                        Text("Triggered \"\(name)\" via \(seq.joined(separator: " "))")
                            .font(.subheadline)
                    } else {
                        Text("No macro matched \(seq.joined(separator: " ")) — buffer discarded")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Label("Armed & listening — perform an algorithm and pause for 2 seconds.", systemImage: "bolt.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
    }

    private var emptyMacrosView: some View {
        VStack(spacing: 12) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(appState.store.macros.isEmpty ? "No Cube Macros Yet" : "No Matching Macros")
                .font(.headline)
            Text(appState.store.macros.isEmpty
                 ? "Create a macro to map any cube algorithm (like R U R' U') to opening an app, opening a website, typing text, running a Shortcut, executing AppleScript, or simulating a hotkey."
                 : "Try a different search term.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if appState.store.macros.isEmpty {
                Button("Add Your First Macro") {
                    appState.openAddMacro()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func macroRow(_ macro: CubeMacro) -> some View {
        GroupBox {
            HStack(spacing: 12) {
                Toggle("", isOn: Binding(
                    get: { macro.isEnabled },
                    set: { _ in appState.store.toggleEnabled(id: macro.id) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)

                Image(systemName: macro.action.systemImageName)
                    .font(.title3)
                    .foregroundStyle(macro.isEnabled ? Color.accentColor : Color.secondary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(macro.name)
                        .font(.headline)
                        .foregroundStyle(macro.isEnabled ? .primary : .secondary)
                    Text(macro.algorithmDisplay)
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                        .foregroundStyle(.primary)
                    Text(macro.actionsSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        appState.openEditMacro(macro)
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .controlSize(.small)
                    .help("Edit Macro")

                    Button(role: .destructive) {
                        appState.store.delete(id: macro.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                    .controlSize(.small)
                    .help("Delete Macro")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var mandatoryCalibrationPopup: some View {
        VStack(spacing: 18) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)

            Text("Calibrate Your Cube")
                .font(.title.weight(.bold))

            Text("Hold your cube in any comfortable orientation, then turn your Right face once and your Top face once.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: bt.calibrationStep == .waitingForRightTurn ? "circle.inset.filled" : "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(bt.calibrationStep == .waitingForRightTurn ? Color.accentColor : Color.green)
                    Text("1. Turn your Right face once")
                        .font(.headline.weight(bt.calibrationStep == .waitingForRightTurn ? .semibold : .regular))
                }

                HStack(spacing: 10) {
                    Image(systemName: bt.calibrationStep == .waitingForTopTurn ? "circle.inset.filled" : "circle")
                        .font(.title3)
                        .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? Color.accentColor : Color.secondary)
                    Text("2. Turn your Top face once")
                        .font(.headline.weight(bt.calibrationStep == .waitingForTopTurn ? .semibold : .regular))
                        .foregroundStyle(bt.calibrationStep == .waitingForTopTurn ? .primary : .secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Button("Reset Calibration") {
                    bt.resetCalibration()
                }
                .controlSize(.regular)

                Spacer()

                Text("Can be disabled in Settings (⌘,)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
