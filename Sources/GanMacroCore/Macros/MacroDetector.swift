import Foundation

/// Runtime idle-based macro detector.
///
/// Buffers incoming moves while armed and calibrated.
/// Never checks for matches continuously while moves stream in; instead, resets a 2-second idle timer
/// on every move and checks for an exact match ONCE when the 2-second gap expires.
@MainActor
public final class MacroDetector: ObservableObject {
    @Published public var isArmed: Bool = true {
        didSet {
            if !isArmed {
                clearBuffer()
            }
        }
    }

    /// Set to true while the Macro Recording sheet is open so runtime macros don't fire during recording.
    @Published public var isPausedForRecording: Bool = false {
        didSet {
            if isPausedForRecording {
                clearBuffer()
            }
        }
    }

    @Published public private(set) var liveBuffer: [String] = []
    @Published public private(set) var lastMatchedMacroName: String?
    @Published public private(set) var lastEvaluatedSequence: [String]?
    @Published public private(set) var lastDidMatch: Bool?

    public let idleInterval: TimeInterval
    private let store: MacroStore
    private let executor: MacroActionExecuting
    private var idleWorkItem: DispatchWorkItem?

    public init(
        store: MacroStore,
        executor: MacroActionExecuting? = nil,
        idleInterval: TimeInterval = 2.0
    ) {
        self.store = store
        self.executor = executor ?? MacroActionExecutor()
        self.idleInterval = idleInterval
    }

    public func handleMove(_ move: String, isConnected: Bool, isCalibrated: Bool) {
        guard !isPausedForRecording, isConnected, isCalibrated else { return }
        if !isArmed && !store.hasEnabledToggleMacro() { return }

        liveBuffer.append(move)

        // Variable buffer: if current buffer is an exact match AND no longer enabled macro
        // shares it as a prefix, fire immediately without waiting for the 2-second idle gap.
        if let match = store.findExactMatch(for: liveBuffer, enabledOnly: true),
           (isArmed || match.actions.contains(.toggleDetection)),
           !store.hasLongerPrefixMatch(for: liveBuffer, enabledOnly: true, toggleOnly: !isArmed) {
            evaluateBufferNow()
            return
        }

        scheduleIdleEvaluation()
    }

    public func clearBuffer() {
        idleWorkItem?.cancel()
        idleWorkItem = nil
        liveBuffer.removeAll()
    }

    /// Exposed for deterministic unit testing of idle-point evaluation.
    public func evaluateBufferNow() {
        idleWorkItem?.cancel()
        idleWorkItem = nil

        let sequence = liveBuffer
        liveBuffer.removeAll()
        guard !sequence.isEmpty else { return }

        lastEvaluatedSequence = sequence
        if let match = store.findExactMatch(for: sequence, enabledOnly: true),
           (isArmed || match.actions.contains(.toggleDetection)) {
            lastDidMatch = true
            lastMatchedMacroName = match.name
            executor.execute(match.actions)
        } else {
            lastDidMatch = false
        }
    }

    private func scheduleIdleEvaluation() {
        idleWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.evaluateBufferNow()
            }
        }
        idleWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + idleInterval, execute: work)
    }
}

/// Recording helper for Step 1 ("Set Algorithm") of Add/Edit Macro.
/// Buffers moves from the first move until a 2-second idle gap closes the buffer,
/// then checks saved macros for an exact match as informational feedback.
@MainActor
public final class MacroRecorder: ObservableObject {
    @Published public private(set) var recordedMoves: [String] = []
    @Published public private(set) var isListening: Bool = false
    @Published public private(set) var isBufferClosed: Bool = false
    @Published public private(set) var duplicateMacroName: String?

    public let idleInterval: TimeInterval
    private let store: MacroStore
    private let editingMacroID: UUID?
    private var idleWorkItem: DispatchWorkItem?

    public init(store: MacroStore, editingMacroID: UUID? = nil, idleInterval: TimeInterval = 2.0) {
        self.store = store
        self.editingMacroID = editingMacroID
        self.idleInterval = idleInterval
    }

    public func startListening(initialMoves: [String] = []) {
        idleWorkItem?.cancel()
        idleWorkItem = nil
        recordedMoves = initialMoves
        isBufferClosed = !initialMoves.isEmpty
        isListening = true
        duplicateMacroName = initialMoves.isEmpty ? nil : store.findExactMatch(for: initialMoves, excludingID: editingMacroID)?.name
    }

    public func restart() {
        startListening(initialMoves: [])
    }

    public func stopListening() {
        idleWorkItem?.cancel()
        idleWorkItem = nil
        isListening = false
    }

    public func handleMove(_ move: String) {
        guard isListening else { return }
        if isBufferClosed {
            // Starting a fresh sequence after a previous 2-second gap
            recordedMoves.removeAll()
            isBufferClosed = false
            duplicateMacroName = nil
        }
        recordedMoves.append(move)
        scheduleIdleClose()
    }

    /// Exposed for deterministic unit testing.
    public func closeBufferNow() {
        idleWorkItem?.cancel()
        idleWorkItem = nil
        guard !recordedMoves.isEmpty else { return }
        isBufferClosed = true
        duplicateMacroName = store.findExactMatch(for: recordedMoves, excludingID: editingMacroID)?.name
    }

    private func scheduleIdleClose() {
        idleWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.closeBufferNow()
            }
        }
        idleWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + idleInterval, execute: work)
    }
}
