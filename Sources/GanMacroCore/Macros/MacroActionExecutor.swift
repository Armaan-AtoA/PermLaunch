import Foundation
import AppKit
import ApplicationServices
import CoreGraphics

public protocol MacroActionExecuting {
    @MainActor func execute(_ action: MacroAction)
    @MainActor func execute(_ actions: [MacroAction])
}

@MainActor
public final class MacroActionExecutor: MacroActionExecuting {
    public var onToggleDetection: (() -> Void)?

    public init(onToggleDetection: (() -> Void)? = nil) {
        self.onToggleDetection = onToggleDetection
    }

    public func execute(_ actions: [MacroAction]) {
        for (index, action) in actions.enumerated() {
            if index == 0 {
                execute(action)
            } else {
                let delay = Double(index) * 0.08
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    self.execute(action)
                }
            }
        }
    }

    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public func execute(_ action: MacroAction) {
        switch action {
        case .launchApp(let appPath, _):
            let url = URL(fileURLWithPath: appPath)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }

        case .openURL(let urlString):
            let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
            if let url = URL(string: normalized) {
                NSWorkspace.shared.open(url)
            }

        case .typeText(let text):
            guard !text.isEmpty else { return }
            DispatchQueue.global(qos: .userInteractive).async {
                let source = CGEventSource(stateID: .combinedSessionState)
                let utf16 = Array(text.utf16)
                let chunkSize = 16
                var index = 0
                while index < utf16.count {
                    let end = min(index + chunkSize, utf16.count)
                    var chunk = Array(utf16[index..<end])
                    if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                       let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                        keyDown.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
                        keyUp.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
                        keyDown.post(tap: .cgSessionEventTap)
                        usleep(5_000)
                        keyUp.post(tap: .cgSessionEventTap)
                        usleep(5_000)
                    }
                    index = end
                }
            }

        case .runShortcut(let name):
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                process.arguments = ["run", name]
                try? process.run()
            }

        case .runAppleScript(let script):
            DispatchQueue.global(qos: .userInitiated).async {
                var errorInfo: NSDictionary?
                if let appleScript = NSAppleScript(source: script) {
                    appleScript.executeAndReturnError(&errorInfo)
                }
            }

        case .simulateKeystroke(let keyCode, let modifiers, _, let holdDurationMs, let repeatCount, let delayBetweenMs):
            let clampedHold = max(5, min(holdDurationMs, 10_000))
            let clampedRepeats = max(1, min(repeatCount, 50))
            let clampedDelay = max(0, min(delayBetweenMs, 10_000))
            DispatchQueue.global(qos: .userInteractive).async {
                var flags = CGEventFlags(rawValue: modifiers)
                flags.insert(.maskNonCoalesced)
                let source = CGEventSource(stateID: .combinedSessionState)
                for i in 0..<clampedRepeats {
                    if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
                       let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false) {
                        keyDown.flags = flags
                        keyUp.flags = flags
                        keyDown.post(tap: .cgSessionEventTap)
                        usleep(useconds_t(clampedHold) * 1000)
                        keyUp.post(tap: .cgSessionEventTap)
                    }
                    if i < clampedRepeats - 1 && clampedDelay > 0 {
                        usleep(useconds_t(clampedDelay) * 1000)
                    }
                }
            }

        case .toggleDetection:
            onToggleDetection?()
        }
    }
}
