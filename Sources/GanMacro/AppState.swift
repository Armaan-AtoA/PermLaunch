import Foundation
import AppKit
import Combine
import GanMacroCore

@MainActor
public final class AppState: ObservableObject {
    public let bluetooth = GanCubeBluetoothManager()
    public let store = MacroStore()
    public let executor = MacroActionExecutor()
    public let detector: MacroDetector

    @Published public var showMenuBarIcon: Bool {
        didSet {
            UserDefaults.standard.set(showMenuBarIcon, forKey: "ganmacro.showMenuBarIcon")
            if !showMenuBarIcon && !showDockIcon {
                showDockIcon = true
            }
            onMenuBarIconToggled?(showMenuBarIcon)
        }
    }

    @Published public var showDockIcon: Bool {
        didSet {
            UserDefaults.standard.set(showDockIcon, forKey: "ganmacro.showDockIcon")
            applyActivationPolicy()
        }
    }

    @Published public var editingMacro: CubeMacro?
    @Published public var isMacroEditorPresented: Bool = false

    public var onMenuBarIconToggled: ((Bool) -> Void)?
    private var cancellables = Set<AnyCancellable>()

    public init() {
        let savedMenuBar = UserDefaults.standard.bool(forKey: "ganmacro.showMenuBarIcon")
        let savedDock = UserDefaults.standard.object(forKey: "ganmacro.showDockIcon") as? Bool ?? true
        self.showMenuBarIcon = savedMenuBar
        self.showDockIcon = savedMenuBar ? savedDock : true
        self.detector = MacroDetector(store: store, executor: executor, idleInterval: 2.0)

        // Forward cube moves to runtime detector
        bluetooth.movePublisher
            .receive(on: RunLoop.main)
            .sink { [weak self] move in
                guard let self else { return }
                self.detector.handleMove(
                    move.move,
                    isConnected: self.bluetooth.connectionState.isConnected,
                    isCalibrated: self.bluetooth.isCalibrated
                )
            }
            .store(in: &cancellables)

        // Forward child ObservableObjects so SwiftUI views update cleanly
        bluetooth.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        detector.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    public func applyActivationPolicy() {
        let shouldShowDock = showDockIcon || !showMenuBarIcon
        NSApp.setActivationPolicy(shouldShowDock ? .regular : .accessory)
    }

    public func openAddMacro() {
        editingMacro = nil
        detector.isPausedForRecording = true
        isMacroEditorPresented = true
    }

    public func openEditMacro(_ macro: CubeMacro) {
        editingMacro = macro
        detector.isPausedForRecording = true
        isMacroEditorPresented = true
    }

    public func closeMacroEditor() {
        isMacroEditorPresented = false
        detector.isPausedForRecording = false
    }
}
