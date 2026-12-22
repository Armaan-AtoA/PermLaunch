import SwiftUI
import AppKit
import Combine
import GanMacroCore

struct InstalledAppItem: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
}

@MainActor
final class MacroEditorModel: ObservableObject {
    enum Step: Int {
        case setAlgorithm = 1
        case setAction = 2
    }

    enum ActionKind: String, CaseIterable, Identifiable {
        case launchApp = "Open App"
        case openURL = "Website"
        case typeText = "Type Text"
        case simulateKeystroke = "Keystroke"
        case runShortcut = "Shortcut"
        case runAppleScript = "AppleScript"
        case toggleDetection = "Pause/Unpause"
        var id: String { rawValue }
    }

    @Published var step: Step = .setAlgorithm
    @Published var macroName: String = ""
    @Published var actions: [MacroAction] = []
    @Published var actionKind: ActionKind = .launchApp

    // Open App
    @Published var appPath: String = ""
    @Published var appName: String = ""
    @Published var installedApps: [InstalledAppItem] = []
    @Published var appSearchText: String = ""

    // Open Website
    @Published var websiteURL: String = ""

    // Type Text
    @Published var textToType: String = ""

    // Shortcut
    @Published var shortcutName: String = ""
    @Published var availableShortcuts: [String] = []

    // AppleScript
    @Published var appleScriptSource: String = "display notification \"Cube macro triggered!\" with title \"PermLaunch\""

    // Keystroke
    @Published var keyCode: UInt16 = 0
    @Published var keyModifiers: UInt64 = 0
    @Published var keyDisplayString: String = ""
    @Published var keyHoldDurationMs: Int = 20
    @Published var keyRepeatCount: Int = 1
    @Published var keyDelayBetweenMs: Int = 50
    @Published var accessibilityGranted: Bool = MacroActionExecutor.isAccessibilityTrusted(prompt: false)

    var moveCancellable: AnyCancellable?
}

struct MacroEditorView: View {
    @ObservedObject var appState: AppState
    let editingMacro: CubeMacro?
    let onDismiss: () -> Void

    @StateObject private var recorder: MacroRecorder
    @StateObject private var vm = MacroEditorModel()

    init(appState: AppState, editingMacro: CubeMacro?, onDismiss: @escaping () -> Void) {
        self.appState = appState
        self.editingMacro = editingMacro
        self.onDismiss = onDismiss
        _recorder = StateObject(wrappedValue: MacroRecorder(
            store: appState.store,
            editingMacroID: editingMacro?.id,
            idleInterval: 2.0
        ))
    }

    private var filteredApps: [InstalledAppItem] {
        let q = vm.appSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return vm.installedApps }
        return vm.installedApps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            stepHeader
            Divider()

            Group {
                if vm.step == .setAlgorithm {
                    step1View
                } else {
                    step2View
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
            footerButtons
        }
        .frame(width: 640, height: 590)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onAppear {
            populateIfEditing()
            recorder.startListening(initialMoves: editingMacro?.moves ?? [])
            vm.moveCancellable = appState.bluetooth.movePublisher
                .receive(on: RunLoop.main)
                .sink { move in
                    guard vm.step == .setAlgorithm, appState.bluetooth.isCalibrated else { return }
                    recorder.handleMove(move.move)
                }
            loadInstalledApps()
            loadAvailableShortcuts()
            vm.accessibilityGranted = MacroActionExecutor.isAccessibilityTrusted(prompt: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            vm.accessibilityGranted = MacroActionExecutor.isAccessibilityTrusted(prompt: false)
        }
        .onDisappear {
            vm.moveCancellable?.cancel()
            recorder.stopListening()
        }
    }

    // MARK: - Header

    private var stepHeader: some View {
        HStack {
            stepBadge(number: 1, title: "Set Algorithm", active: vm.step == .setAlgorithm)
            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
                .font(.caption)
            stepBadge(number: 2, title: "Set Action", active: vm.step == .setAction)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func stepBadge(number: Int, title: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .frame(width: 20, height: 20)
                .background(active ? Color.accentColor : Color.secondary.opacity(0.25), in: Circle())
                .foregroundStyle(active ? .white : .primary)
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
        }
    }

    // MARK: - Step 1: Set Algorithm

    private var step1View: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                HStack(spacing: 10) {
                    Image(systemName: "cube.transparent")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Orientation Reminder")
                            .font(.subheadline.weight(.semibold))
                        if appState.bluetooth.isCalibrated {
                            Text("Hold the cube in your calibrated orientation: \(appState.bluetooth.calibrationDescription).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Turn your Right face once, then your Top face once to calibrate before recording.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !appState.bluetooth.connectionState.isConnected {
                Label("Connect your smartcube in the main window to record moves.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if !appState.bluetooth.isCalibrated {
                HStack {
                    Label("Cube not calibrated yet — turn Right then Top face.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recorded Move Sequence")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if !recorder.recordedMoves.isEmpty {
                        Button("Clear / Re-record") {
                            recorder.restart()
                        }
                        .controlSize(.small)
                    }
                }

                GroupBox {
                    if recorder.recordedMoves.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "waveform.path")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("Listening for moves… Perform your algorithm on the cube.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("Pause for 2 seconds after the last turn to close the buffer.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 130)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(recorder.recordedMoves.joined(separator: " "))
                                .font(.system(.title3, design: .monospaced).weight(.semibold))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack {
                                Text("\(recorder.recordedMoves.count) moves")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if recorder.isBufferClosed {
                                    Label("Buffer closed (2s idle)", systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                } else {
                                    HStack(spacing: 4) {
                                        ProgressView().scaleEffect(0.6)
                                        Text("Waiting for next move or 2s pause…")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                    }
                }
            }

            if recorder.isBufferClosed && !recorder.recordedMoves.isEmpty {
                if let duplicate = recorder.duplicateMacroName {
                    Label("Informational: This exact sequence already matches saved macro \"\(duplicate)\".", systemImage: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Label("Unique sequence captured. Confirm to proceed to action setup.", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Step 2: Set Action

    private var step2View: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Algorithm:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(recorder.recordedMoves.joined(separator: " "))
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Macro Name")
                        .font(.subheadline.weight(.medium))
                    TextField("e.g. Open Safari, Type Email, Run Focus Shortcut", text: $vm.macroName)
                        .textFieldStyle(.roundedBorder)
                }

                if !vm.actions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Queued Actions (\(vm.actions.count))")
                            .font(.subheadline.weight(.medium))
                        ForEach(Array(vm.actions.enumerated()), id: \.offset) { index, act in
                            HStack(spacing: 8) {
                                Image(systemName: act.systemImageName)
                                    .foregroundStyle(Color.accentColor)
                                Text("\(index + 1). \(act.summary)")
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    vm.actions.remove(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(vm.actions.isEmpty ? "Action Type" : "Add Another Action")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Button {
                            if let act = buildCurrentAction() {
                                vm.actions.append(act)
                                resetCurrentActionFields()
                            }
                        } label: {
                            Label("Add Action", systemImage: "plus.circle")
                        }
                        .controlSize(.small)
                        .disabled(!canBuildCurrentAction)
                    }
                    Picker("Action Type", selection: $vm.actionKind) {
                        ForEach(MacroEditorModel.ActionKind.allCases) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                GroupBox {
                    actionConfigView
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private var actionConfigView: some View {
        switch vm.actionKind {
        case .launchApp:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Search installed apps…", text: $vm.appSearchText)
                        .textFieldStyle(.roundedBorder)
                    Button("Browse…") {
                        pickApplication()
                    }
                    .controlSize(.small)
                }

                if !vm.appName.isEmpty {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: vm.appPath))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text("Selected: \(vm.appName)")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(6)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                }

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredApps) { item in
                            Button {
                                vm.appPath = item.path
                                vm.appName = item.name
                                if vm.macroName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    vm.macroName = "Open \(item.name)"
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                    Text(item.name)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if vm.appPath == item.path {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    vm.appPath == item.path ? Color.accentColor.opacity(0.12) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 190)
            }

        case .openURL:
            VStack(alignment: .leading, spacing: 8) {
                Text("Website URL")
                    .font(.caption.weight(.medium))
                TextField("https://example.com", text: $vm.websiteURL)
                    .textFieldStyle(.roundedBorder)
                Text("Opens in your default web browser. Scheme defaults to https:// if omitted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .typeText:
            VStack(alignment: .leading, spacing: 8) {
                Text("Text to Type")
                    .font(.caption.weight(.medium))
                TextEditor(text: $vm.textToType)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 110)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))
                if !vm.accessibilityGranted {
                    accessibilityWarningRow
                }
            }

        case .simulateKeystroke:
            VStack(alignment: .leading, spacing: 10) {
                Text("Keystroke / Hotkey")
                    .font(.caption.weight(.medium))
                KeystrokeRecorderView(
                    keyCode: $vm.keyCode,
                    modifiers: $vm.keyModifiers,
                    displayString: $vm.keyDisplayString,
                    holdDurationMs: $vm.keyHoldDurationMs,
                    repeatCount: $vm.keyRepeatCount,
                    delayBetweenMs: $vm.keyDelayBetweenMs
                )
                if !vm.accessibilityGranted {
                    accessibilityWarningRow
                }
            }

        case .runShortcut:
            VStack(alignment: .leading, spacing: 8) {
                Text("macOS Shortcut Name (Custom or From Shortcuts App)")
                    .font(.caption.weight(.medium))
                TextField("Exact shortcut name", text: $vm.shortcutName)
                    .textFieldStyle(.roundedBorder)
                if !vm.availableShortcuts.isEmpty {
                    Picker("Pick from your Shortcuts:", selection: $vm.shortcutName) {
                        Text("Select…").tag("")
                        ForEach(vm.availableShortcuts, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .font(.caption)
                }
            }

        case .runAppleScript:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("AppleScript Snippet")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("Test Script") {
                        appState.executor.execute(.runAppleScript(script: vm.appleScriptSource))
                    }
                    .controlSize(.small)
                }
                TextEditor(text: $vm.appleScriptSource)
                    .font(.system(.caption, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 140)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))
            }

        case .toggleDetection:
            VStack(alignment: .leading, spacing: 8) {
                Label("Pause / Unpause Detection", systemImage: "pause.circle")
                    .font(.subheadline.weight(.medium))
                Text("Toggles macro detection between Armed and Paused. This algorithm still works even while detection is paused so you can unpause with your cube.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var accessibilityWarningRow: some View {
        HStack {
            Label("Accessibility permission is required to type or send keystrokes.", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.orange)
            Spacer()
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.small)
            Button("Prompt") {
                _ = MacroActionExecutor.isAccessibilityTrusted(prompt: true)
            }
            .controlSize(.small)
        }
    }

    // MARK: - Footer

    private var footerButtons: some View {
        HStack {
            Button("Cancel") {
                onDismiss()
            }

            Spacer()

            if vm.step == .setAlgorithm {
                Button("Next: Set Action →") {
                    if !recorder.isBufferClosed && !recorder.recordedMoves.isEmpty {
                        recorder.closeBufferNow()
                    }
                    recorder.stopListening()
                    vm.step = .setAction
                }
                .buttonStyle(.borderedProminent)
                .disabled(recorder.recordedMoves.isEmpty)
            } else {
                Button("← Back") {
                    vm.step = .setAlgorithm
                    recorder.startListening(initialMoves: recorder.recordedMoves)
                }
                Button("Save Macro") {
                    saveMacro()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var canBuildCurrentAction: Bool {
        switch vm.actionKind {
        case .launchApp: return !vm.appPath.isEmpty
        case .openURL: return !vm.websiteURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .typeText: return !vm.textToType.isEmpty
        case .runShortcut: return !vm.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .runAppleScript: return !vm.appleScriptSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .simulateKeystroke: return !vm.keyDisplayString.isEmpty
        case .toggleDetection: return true
        }
    }

    private var canSave: Bool {
        guard !recorder.recordedMoves.isEmpty else { return false }
        return !vm.actions.isEmpty || canBuildCurrentAction
    }

    private func buildCurrentAction() -> MacroAction? {
        guard canBuildCurrentAction else { return nil }
        switch vm.actionKind {
        case .launchApp:
            return .launchApp(appPath: vm.appPath, appName: vm.appName)
        case .openURL:
            return .openURL(urlString: vm.websiteURL.trimmingCharacters(in: .whitespacesAndNewlines))
        case .typeText:
            return .typeText(text: vm.textToType)
        case .runShortcut:
            return .runShortcut(name: vm.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines))
        case .runAppleScript:
            return .runAppleScript(script: vm.appleScriptSource)
        case .simulateKeystroke:
            return .simulateKeystroke(
                keyCode: vm.keyCode,
                modifiers: vm.keyModifiers,
                displayString: vm.keyDisplayString,
                holdDurationMs: vm.keyHoldDurationMs,
                repeatCount: vm.keyRepeatCount,
                delayBetweenMs: vm.keyDelayBetweenMs
            )
        case .toggleDetection:
            return .toggleDetection
        }
    }

    private func resetCurrentActionFields() {
        vm.appPath = ""
        vm.appName = ""
        vm.websiteURL = ""
        vm.textToType = ""
        vm.shortcutName = ""
        vm.keyDisplayString = ""
    }

    // MARK: - Helpers

    private func populateIfEditing() {
        guard let macro = editingMacro else { return }
        vm.macroName = macro.name
        vm.actions = macro.actions
        if let first = macro.actions.first {
            switch first {
            case .launchApp(let path, let name):
                vm.actionKind = .launchApp
                vm.appPath = path
                vm.appName = name
            case .openURL(let url):
                vm.actionKind = .openURL
                vm.websiteURL = url
            case .typeText(let text):
                vm.actionKind = .typeText
                vm.textToType = text
            case .runShortcut(let name):
                vm.actionKind = .runShortcut
                vm.shortcutName = name
            case .runAppleScript(let script):
                vm.actionKind = .runAppleScript
                vm.appleScriptSource = script
            case .simulateKeystroke(let code, let mods, let display, let holdMs, let repeats, let delayMs):
                vm.actionKind = .simulateKeystroke
                vm.keyCode = code
                vm.keyModifiers = mods
                vm.keyDisplayString = display
                vm.keyHoldDurationMs = holdMs
                vm.keyRepeatCount = repeats
                vm.keyDelayBetweenMs = delayMs
            case .toggleDetection:
                vm.actionKind = .toggleDetection
            }
        }
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            vm.appPath = url.path
            vm.appName = url.deletingPathExtension().lastPathComponent
            if vm.macroName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                vm.macroName = "Open \(vm.appName)"
            }
        }
    }

    private func loadInstalledApps() {
        DispatchQueue.global(qos: .userInitiated).async {
            let searchDirs = [
                "/Applications",
                "/System/Applications",
                "/System/Applications/Utilities",
                NSHomeDirectory() + "/Applications"
            ]
            var byPath: [String: InstalledAppItem] = [:]
            let fm = FileManager.default
            for dir in searchDirs {
                guard let contents = try? fm.contentsOfDirectory(atPath: dir) else { continue }
                for entry in contents where entry.hasSuffix(".app") {
                    let fullPath = (dir as NSString).appendingPathComponent(entry)
                    let name = (entry as NSString).deletingPathExtension
                    byPath[fullPath] = InstalledAppItem(id: fullPath, name: name, path: fullPath)
                }
            }
            let sorted = byPath.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async {
                vm.installedApps = sorted
            }
        }
    }

    private func loadAvailableShortcuts() {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let pipe = Pipe()
            process.standardOutput = pipe
            try? process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            let list = output
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            DispatchQueue.main.async {
                vm.availableShortcuts = list
            }
        }
    }

    private func saveMacro() {
        let finalName = vm.macroName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = finalName.isEmpty ? vm.actionKind.rawValue : finalName

        var finalActions = vm.actions
        if finalActions.isEmpty, let current = buildCurrentAction() {
            finalActions.append(current)
        }
        guard !finalActions.isEmpty else { return }

        if var existing = editingMacro {
            existing.name = resolvedName
            existing.moves = recorder.recordedMoves
            existing.actions = finalActions
            appState.store.update(existing)
        } else {
            let newMacro = CubeMacro(
                name: resolvedName,
                moves: recorder.recordedMoves,
                actions: finalActions
            )
            appState.store.add(newMacro)
        }
        onDismiss()
    }
}
