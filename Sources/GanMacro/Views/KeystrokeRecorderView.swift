import SwiftUI
import AppKit
import Carbon.HIToolbox

enum KeyModifierOption: String, CaseIterable, Identifiable {
    case none = "None"
    case command = "⌘ Cmd"
    case option = "⌥ Opt"
    case control = "⌃ Ctrl"
    case shift = "⇧ Shift"

    var id: String { rawValue }

    var shortSymbol: String {
        switch self {
        case .none: return ""
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }

    var cgFlag: CGEventFlags {
        switch self {
        case .none: return []
        case .command: return .maskCommand
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .shift: return .maskShift
        }
    }
}

struct KeyOption: Identifiable, Hashable {
    let keyCode: UInt16
    let label: String
    var id: UInt16 { keyCode }

    static let allKeys: [KeyOption] = [
        // Special / Navigation
        KeyOption(keyCode: UInt16(kVK_Tab), label: "Tab"),
        KeyOption(keyCode: UInt16(kVK_Space), label: "Space"),
        KeyOption(keyCode: UInt16(kVK_Return), label: "Return"),
        KeyOption(keyCode: UInt16(kVK_Escape), label: "Escape"),
        KeyOption(keyCode: UInt16(kVK_Delete), label: "Delete"),
        KeyOption(keyCode: UInt16(kVK_ForwardDelete), label: "Fwd Delete"),
        KeyOption(keyCode: UInt16(kVK_UpArrow), label: "↑ Up"),
        KeyOption(keyCode: UInt16(kVK_DownArrow), label: "↓ Down"),
        KeyOption(keyCode: UInt16(kVK_LeftArrow), label: "← Left"),
        KeyOption(keyCode: UInt16(kVK_RightArrow), label: "→ Right"),

        // Letters A-Z
        KeyOption(keyCode: UInt16(kVK_ANSI_A), label: "A"),
        KeyOption(keyCode: UInt16(kVK_ANSI_B), label: "B"),
        KeyOption(keyCode: UInt16(kVK_ANSI_C), label: "C"),
        KeyOption(keyCode: UInt16(kVK_ANSI_D), label: "D"),
        KeyOption(keyCode: UInt16(kVK_ANSI_E), label: "E"),
        KeyOption(keyCode: UInt16(kVK_ANSI_F), label: "F"),
        KeyOption(keyCode: UInt16(kVK_ANSI_G), label: "G"),
        KeyOption(keyCode: UInt16(kVK_ANSI_H), label: "H"),
        KeyOption(keyCode: UInt16(kVK_ANSI_I), label: "I"),
        KeyOption(keyCode: UInt16(kVK_ANSI_J), label: "J"),
        KeyOption(keyCode: UInt16(kVK_ANSI_K), label: "K"),
        KeyOption(keyCode: UInt16(kVK_ANSI_L), label: "L"),
        KeyOption(keyCode: UInt16(kVK_ANSI_M), label: "M"),
        KeyOption(keyCode: UInt16(kVK_ANSI_N), label: "N"),
        KeyOption(keyCode: UInt16(kVK_ANSI_O), label: "O"),
        KeyOption(keyCode: UInt16(kVK_ANSI_P), label: "P"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Q), label: "Q"),
        KeyOption(keyCode: UInt16(kVK_ANSI_R), label: "R"),
        KeyOption(keyCode: UInt16(kVK_ANSI_S), label: "S"),
        KeyOption(keyCode: UInt16(kVK_ANSI_T), label: "T"),
        KeyOption(keyCode: UInt16(kVK_ANSI_U), label: "U"),
        KeyOption(keyCode: UInt16(kVK_ANSI_V), label: "V"),
        KeyOption(keyCode: UInt16(kVK_ANSI_W), label: "W"),
        KeyOption(keyCode: UInt16(kVK_ANSI_X), label: "X"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Y), label: "Y"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Z), label: "Z"),

        // Numbers 0-9
        KeyOption(keyCode: UInt16(kVK_ANSI_1), label: "1"),
        KeyOption(keyCode: UInt16(kVK_ANSI_2), label: "2"),
        KeyOption(keyCode: UInt16(kVK_ANSI_3), label: "3"),
        KeyOption(keyCode: UInt16(kVK_ANSI_4), label: "4"),
        KeyOption(keyCode: UInt16(kVK_ANSI_5), label: "5"),
        KeyOption(keyCode: UInt16(kVK_ANSI_6), label: "6"),
        KeyOption(keyCode: UInt16(kVK_ANSI_7), label: "7"),
        KeyOption(keyCode: UInt16(kVK_ANSI_8), label: "8"),
        KeyOption(keyCode: UInt16(kVK_ANSI_9), label: "9"),
        KeyOption(keyCode: UInt16(kVK_ANSI_0), label: "0"),

        // Function Keys
        KeyOption(keyCode: UInt16(kVK_F1), label: "F1"),
        KeyOption(keyCode: UInt16(kVK_F2), label: "F2"),
        KeyOption(keyCode: UInt16(kVK_F3), label: "F3"),
        KeyOption(keyCode: UInt16(kVK_F4), label: "F4"),
        KeyOption(keyCode: UInt16(kVK_F5), label: "F5"),
        KeyOption(keyCode: UInt16(kVK_F6), label: "F6"),
        KeyOption(keyCode: UInt16(kVK_F7), label: "F7"),
        KeyOption(keyCode: UInt16(kVK_F8), label: "F8"),
        KeyOption(keyCode: UInt16(kVK_F9), label: "F9"),
        KeyOption(keyCode: UInt16(kVK_F10), label: "F10"),
        KeyOption(keyCode: UInt16(kVK_F11), label: "F11"),
        KeyOption(keyCode: UInt16(kVK_F12), label: "F12"),

        // Punctuation
        KeyOption(keyCode: UInt16(kVK_ANSI_Minus), label: "-"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Equal), label: "="),
        KeyOption(keyCode: UInt16(kVK_ANSI_LeftBracket), label: "["),
        KeyOption(keyCode: UInt16(kVK_ANSI_RightBracket), label: "]"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Backslash), label: "\\"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Semicolon), label: ";"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Quote), label: "'"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Comma), label: ","),
        KeyOption(keyCode: UInt16(kVK_ANSI_Period), label: "."),
        KeyOption(keyCode: UInt16(kVK_ANSI_Slash), label: "/"),
        KeyOption(keyCode: UInt16(kVK_ANSI_Grave), label: "`")
    ]
}

@MainActor
final class KeystrokeDropdownModel: ObservableObject {
    @Published var modifier1: KeyModifierOption = .none
    @Published var modifier2: KeyModifierOption = .none
    @Published var selectedKeyCode: UInt16 = UInt16(kVK_Tab)
    @Published var isRecording = false
    @Published var showManualEntry = false
    @Published var hasInitialized = false
    var eventMonitor: Any?
}

struct KeystrokeRecorderView: View {
    @Binding var keyCode: UInt16
    @Binding var modifiers: UInt64
    @Binding var displayString: String
    @Binding var holdDurationMs: Int
    @Binding var repeatCount: Int
    @Binding var delayBetweenMs: Int

    @StateObject private var model = KeystrokeDropdownModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    toggleRecording()
                } label: {
                    Label(
                        model.isRecording ? "Press shortcut now… (Esc to cancel)" : "Record Keystroke",
                        systemImage: model.isRecording ? "record.circle.fill" : "keyboard"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecording ? .orange : .accentColor)

                Button(model.showManualEntry ? "Hide Manual" : "Manual Entry") {
                    model.showManualEntry.toggle()
                }
                .controlSize(.small)

                Spacer()

                if !displayString.isEmpty {
                    Text(displayString)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.15), lineWidth: 1))
                }
            }

            if model.showManualEntry {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Manual Shortcut Builder (for system-intercepted hotkeys like ⌘+Tab)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        Picker("Modifier 1", selection: $model.modifier1) {
                            ForEach(KeyModifierOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)

                        Text("+").foregroundStyle(.secondary)

                        Picker("Modifier 2", selection: $model.modifier2) {
                            ForEach(KeyModifierOption.allCases) { opt in
                                Text(opt.rawValue).tag(opt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)

                        Text("+").foregroundStyle(.secondary)

                        Picker("Key", selection: $model.selectedKeyCode) {
                            ForEach(KeyOption.allKeys) { key in
                                Text(key.label).tag(key.keyCode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 115)
                    }
                }
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Timing & Repeat Details")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Text("Hold:")
                            .font(.caption)
                        Stepper("\(holdDurationMs) ms", value: $holdDurationMs, in: 10...5000, step: 10)
                            .font(.caption.monospacedDigit())
                    }

                    HStack(spacing: 6) {
                        Text("Repeats:")
                            .font(.caption)
                        Stepper("\(repeatCount)×", value: $repeatCount, in: 1...50)
                            .font(.caption.monospacedDigit())
                    }
                }

                if repeatCount > 1 {
                    HStack(spacing: 6) {
                        Text("Delay between clicks:")
                            .font(.caption)
                        Stepper("\(delayBetweenMs) ms", value: $delayBetweenMs, in: 0...5000, step: 10)
                            .font(.caption.monospacedDigit())
                    }
                }
            }
        }
        .onAppear {
            loadFromBindings()
        }
        .onDisappear {
            stopRecording()
        }
        .onChange(of: model.modifier1) { _, _ in
            if model.showManualEntry { syncToBindings() }
        }
        .onChange(of: model.modifier2) { _, _ in
            if model.showManualEntry { syncToBindings() }
        }
        .onChange(of: model.selectedKeyCode) { _, _ in
            if model.showManualEntry { syncToBindings() }
        }
    }

    private func toggleRecording() {
        if model.isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        model.isRecording = true
        model.eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifierOnlyKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
            if modifierOnlyKeyCodes.contains(event.keyCode) {
                return nil
            }

            let relevantFlags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == UInt16(kVK_Escape) && relevantFlags.isEmpty {
                stopRecording()
                return nil
            }

            var cgFlags = CGEventFlags()
            var matchedMods: [KeyModifierOption] = []
            if relevantFlags.contains(.command) {
                cgFlags.insert(.maskCommand)
                matchedMods.append(.command)
            }
            if relevantFlags.contains(.option) {
                cgFlags.insert(.maskAlternate)
                matchedMods.append(.option)
            }
            if relevantFlags.contains(.control) {
                cgFlags.insert(.maskControl)
                matchedMods.append(.control)
            }
            if relevantFlags.contains(.shift) {
                cgFlags.insert(.maskShift)
                matchedMods.append(.shift)
            }

            model.modifier1 = matchedMods.count > 0 ? matchedMods[0] : .none
            model.modifier2 = matchedMods.count > 1 ? matchedMods[1] : .none
            model.selectedKeyCode = event.keyCode

            keyCode = event.keyCode
            modifiers = cgFlags.rawValue
            displayString = Self.formatRecorded(
                keyCode: event.keyCode,
                mods: matchedMods,
                chars: event.charactersIgnoringModifiers
            )
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        model.isRecording = false
        if let monitor = model.eventMonitor {
            NSEvent.removeMonitor(monitor)
            model.eventMonitor = nil
        }
    }

    private static func formatRecorded(keyCode: UInt16, mods: [KeyModifierOption], chars: String?) -> String {
        var parts = mods.map { $0.shortSymbol }
        if let known = KeyOption.allKeys.first(where: { $0.keyCode == keyCode }) {
            parts.append(known.label)
        } else if let chars, !chars.isEmpty {
            parts.append(chars.uppercased())
        } else {
            parts.append("Key(\(keyCode))")
        }
        return parts.joined(separator: " + ")
    }

    private func loadFromBindings() {
        guard !model.hasInitialized else { return }
        model.hasInitialized = true

        if !displayString.isEmpty {
            let flags = CGEventFlags(rawValue: modifiers)
            var matched: [KeyModifierOption] = []
            if flags.contains(.maskCommand) { matched.append(.command) }
            if flags.contains(.maskAlternate) { matched.append(.option) }
            if flags.contains(.maskControl) { matched.append(.control) }
            if flags.contains(.maskShift) { matched.append(.shift) }
            model.modifier1 = matched.count > 0 ? matched[0] : .none
            model.modifier2 = matched.count > 1 ? matched[1] : .none
            if KeyOption.allKeys.contains(where: { $0.keyCode == keyCode }) {
                model.selectedKeyCode = keyCode
            }
        }
    }

    private func syncToBindings() {
        var flags = CGEventFlags()
        flags.formUnion(model.modifier1.cgFlag)
        flags.formUnion(model.modifier2.cgFlag)

        var parts: [String] = []
        if model.modifier1 != .none { parts.append(model.modifier1.shortSymbol) }
        if model.modifier2 != .none && model.modifier2 != model.modifier1 {
            parts.append(model.modifier2.shortSymbol)
        }
        let keyLabel = KeyOption.allKeys.first(where: { $0.keyCode == model.selectedKeyCode })?.label ?? "Key"
        parts.append(keyLabel)

        keyCode = model.selectedKeyCode
        modifiers = flags.rawValue
        displayString = parts.joined(separator: " + ")
    }
}
