import Foundation
import SwiftUI
import AppKit
import Combine
import GanMacroCore

public enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var systemImageName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon.fill"
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    public let bluetooth = GanCubeBluetoothManager()
    public let store = MacroStore()
    public let executor = MacroActionExecutor()
    public let detector: MacroDetector

    @Published public var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: "permlaunch.appearanceMode")
            applyAppearance()
        }
    }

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

    @Published public var requireCalibrationPopup: Bool {
        didSet {
            UserDefaults.standard.set(requireCalibrationPopup, forKey: "permlaunch.requireCalibrationPopup")
        }
    }

    @Published public var editingMacro: CubeMacro?
    @Published public var isMacroEditorPresented: Bool = false

    public var onMenuBarIconToggled: ((Bool) -> Void)?
    private var cancellables = Set<AnyCancellable>()

    public init() {
        let savedMenuBar = UserDefaults.standard.bool(forKey: "ganmacro.showMenuBarIcon")
        let savedDock = UserDefaults.standard.object(forKey: "ganmacro.showDockIcon") as? Bool ?? true
        let savedAppearance = UserDefaults.standard.string(forKey: "permlaunch.appearanceMode")
            .flatMap(AppAppearanceMode.init(rawValue:)) ?? .system
        let savedCalPopup = UserDefaults.standard.object(forKey: "permlaunch.requireCalibrationPopup") as? Bool ?? true
        self.appearanceMode = savedAppearance
        self.requireCalibrationPopup = savedCalPopup
        self.showMenuBarIcon = savedMenuBar
        self.showDockIcon = savedMenuBar ? savedDock : true
        self.detector = MacroDetector(store: store, executor: executor, idleInterval: 2.0)
        self.executor.onToggleDetection = { [weak self] in
            self?.detector.isArmed.toggle()
        }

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

    public func applyAppearance() {
        switch appearanceMode {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    public func cycleAppearance() {
        let all = AppAppearanceMode.allCases
        if let idx = all.firstIndex(of: appearanceMode) {
            appearanceMode = all[(idx + 1) % all.count]
        }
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
