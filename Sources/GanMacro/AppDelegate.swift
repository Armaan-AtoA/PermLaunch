import SwiftUI
import AppKit
import GanMacroCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.applyActivationPolicy()
        appState.applyAppearance()

        appState.onMenuBarIconToggled = { [weak self] enabled in
            self?.updateStatusItem(enabled: enabled)
        }
        updateStatusItem(enabled: appState.showMenuBarIcon)

        if !UserDefaults.standard.bool(forKey: "permlaunch.didPromptAccessibility") {
            UserDefaults.standard.set(true, forKey: "permlaunch.didPromptAccessibility")
            _ = MacroActionExecutor.isAccessibilityTrusted(prompt: true)
        }

        if !appState.bluetooth.connectionState.isConnected {
            appState.bluetooth.startScanning()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the background if the user has the menu bar icon enabled; otherwise quit normally.
        return !appState.showMenuBarIcon
    }

    func updateStatusItem(enabled: Bool) {
        if enabled {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    let image = NSImage(systemSymbolName: "cube", accessibilityDescription: "PermLaunch")
                    image?.isTemplate = true
                    button.image = image
                    button.action = #selector(togglePopover(_:))
                    button.target = self
                }
                statusItem = item

                let pop = NSPopover()
                pop.contentSize = NSSize(width: 360, height: 500)
                pop.behavior = .transient
                pop.animates = true
                pop.contentViewController = NSHostingController(
                    rootView: MenuBarPopoverView(
                        appState: appState,
                        onOpenMainWindow: { [weak self] in
                            self?.popover?.performClose(nil)
                            NSApp.activate(ignoringOtherApps: true)
                            NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                        },
                        onAddMacro: { [weak self] in
                            self?.popover?.performClose(nil)
                            NSApp.activate(ignoringOtherApps: true)
                            self?.appState.openAddMacro()
                        },
                        onEditMacro: { [weak self] macro in
                            self?.popover?.performClose(nil)
                            NSApp.activate(ignoringOtherApps: true)
                            self?.appState.openEditMacro(macro)
                        }
                    )
                )
                popover = pop
            }
        } else {
            popover?.performClose(nil)
            popover = nil
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
