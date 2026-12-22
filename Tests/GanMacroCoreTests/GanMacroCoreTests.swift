import Foundation
import Testing
@testable import GanMacroCore

@Suite("GanMacroCore Tests")
@MainActor
struct GanMacroCoreTests {

    @Test("Extract MAC and reversed salt from CoreBluetooth manufacturer data")
    func extractMACAndSalt() {
        // CoreBluetooth manufacturer data: 2-byte little-endian CIC (0x01, 0x00) + 9-byte payload
        // Last 6 bytes of payload are reversed MAC: [0x66, 0x55, 0x44, 0x33, 0x22, 0x11] -> MAC 11:22:33:44:55:66
        let mfgData = Data([0x01, 0x00, 0xAA, 0xBB, 0xCC, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11])
        let mac = GanCubeDefinitions.extractMAC(fromManufacturerData: mfgData)
        #expect(mac == "11:22:33:44:55:66")

        let salt = GanCubeDefinitions.salt(fromMAC: mac!)
        #expect(salt == [0x66, 0x55, 0x44, 0x33, 0x22, 0x11])
    }

    @Test("AES-128-CBC encrypter round-trip for 20-byte GAN payload")
    func encrypterRoundTrip20Bytes() throws {
        let encrypter = try GanCubeEncrypter(
            keyPair: GanCubeDefinitions.ganDefaultKey,
            mac: "AA:BB:CC:DD:EE:FF"
        )
        let original = Data((0..<20).map { UInt8($0 * 7) })
        let encrypted = try encrypter.encrypt(original)
        #expect(encrypted != original)
        let decrypted = try encrypter.decrypt(encrypted)
        #expect(decrypted == original)
    }

    @Test("Gen2 protocol decodes moves only after initial facelets packet")
    func gen2ProtocolMoveDecoding() throws {
        let driver = GanGen2ProtocolDriver()

        // 1. Move before facelets should be ignored (lastSerial == -1)
        let preFaceletsMove = makeGen2MovePacket(serial: 1, face: 1, direction: 0) // R
        let ignored = driver.handleStateEvent(preFaceletsMove, timestamp: 1.0, sendRawCommand: { _ in }, requestDisconnect: {})
        #expect(ignored.isEmpty)

        // 2. Facelets packet initializes lastSerial = 10
        var faceletsBytes = [UInt8](repeating: 0, count: 20)
        faceletsBytes[0] = 0x40 // eventType=0x04
        faceletsBytes[1] = 0xA0 // serial=10
        let faceEvents = driver.handleStateEvent(Data(faceletsBytes), timestamp: 1.1, sendRawCommand: { _ in }, requestDisconnect: {})
        #expect(faceEvents.count == 1)

        // 3. Move R (face=1, dir=0) with serial=11
        let move1 = makeGen2MovePacket(serial: 11, face: 1, direction: 0)
        let ev1 = driver.handleStateEvent(move1, timestamp: 1.2, sendRawCommand: { _ in }, requestDisconnect: {})
        guard case .move(let m1)? = ev1.first else {
            Issue.record("Expected move event for R")
            return
        }
        #expect(m1.move == "R")
        #expect(m1.serial == 11)

        // 4. Move U' (face=0, dir=1) with serial=12
        let move2 = makeGen2MovePacket(serial: 12, face: 0, direction: 1)
        let ev2 = driver.handleStateEvent(move2, timestamp: 1.3, sendRawCommand: { _ in }, requestDisconnect: {})
        guard case .move(let m2)? = ev2.first else {
            Issue.record("Expected move event for U'")
            return
        }
        #expect(m2.move == "U'")
        #expect(m2.serial == 12)
    }

    @Test("Variable buffer waits when longer prefix exists, fires instantly when unique")
    func variableBufferPrefixAndInstantMatching() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_macros_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = MacroStore(fileURL: tempURL)
        let shortMacro = CubeMacro(name: "Short", moves: ["R", "U"], action: .runShortcut(name: "Short"))
        let longMacro = CubeMacro(name: "Sexy Move", moves: ["R", "U", "R'", "U'"], action: .runShortcut(name: "Sexy"))
        let leftMacro = CubeMacro(name: "Left", moves: ["L'", "U'", "L", "U"], actions: [
            .runShortcut(name: "Left1"),
            .openURL(urlString: "https://example.com")
        ])
        store.add(shortMacro)
        store.add(longMacro)
        store.add(leftMacro)

        let mockExec = MockExecutor()
        let detector = MacroDetector(store: store, executor: mockExec, idleInterval: 2.0)

        // 1. Stream R, U -> matches Short, but Sexy Move has it as prefix, so MUST wait
        detector.handleMove("R", isConnected: true, isCalibrated: true)
        detector.handleMove("U", isConnected: true, isCalibrated: true)
        #expect(mockExec.executed.isEmpty)

        // Continuing to R', U' -> nothing longer starts with R U R' U', so fires INSTANTLY!
        detector.handleMove("R'", isConnected: true, isCalibrated: true)
        detector.handleMove("U'", isConnected: true, isCalibrated: true)
        #expect(mockExec.executed == [.runShortcut(name: "Sexy")])
        #expect(detector.liveBuffer.isEmpty)

        // 2. If user stops at R, U and idle expires, Short fires
        mockExec.executed.removeAll()
        detector.handleMove("R", isConnected: true, isCalibrated: true)
        detector.handleMove("U", isConnected: true, isCalibrated: true)
        #expect(mockExec.executed.isEmpty)
        detector.evaluateBufferNow()
        #expect(mockExec.executed == [.runShortcut(name: "Short")])

        // 3. Multi-action macro fires all actions instantly when no longer prefix exists
        mockExec.executed.removeAll()
        detector.handleMove("L'", isConnected: true, isCalibrated: true)
        detector.handleMove("U'", isConnected: true, isCalibrated: true)
        detector.handleMove("L", isConnected: true, isCalibrated: true)
        detector.handleMove("U", isConnected: true, isCalibrated: true)
        #expect(mockExec.executed == [.runShortcut(name: "Left1"), .openURL(urlString: "https://example.com")])
    }

    @Test("Toggle Detection macro works even while paused")
    func toggleDetectionWorksWhenPaused() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_macros_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = MacroStore(fileURL: tempURL)
        store.add(CubeMacro(name: "Toggle", moves: ["F", "F'"], action: .toggleDetection))
        store.add(CubeMacro(name: "Other", moves: ["R", "R'"], action: .runShortcut(name: "Other")))

        let mockExec = MockExecutor()
        let detector = MacroDetector(store: store, executor: mockExec, idleInterval: 2.0)
        detector.isArmed = false

        // Non-toggle macro must NOT fire while paused
        detector.handleMove("R", isConnected: true, isCalibrated: true)
        detector.handleMove("R'", isConnected: true, isCalibrated: true)
        detector.evaluateBufferNow()
        #expect(mockExec.executed.isEmpty)

        // Toggle macro MUST fire while paused
        detector.handleMove("F", isConnected: true, isCalibrated: true)
        detector.handleMove("F'", isConnected: true, isCalibrated: true)
        #expect(mockExec.executed == [.toggleDetection])
    }

    @Test("Non-matching sequence discards buffer without firing")
    func noMatchDiscardsBuffer() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_macros_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = MacroStore(fileURL: tempURL)
        store.add(CubeMacro(name: "A", moves: ["R", "U"], action: .runShortcut(name: "A")))

        let mockExec = MockExecutor()
        let detector = MacroDetector(store: store, executor: mockExec, idleInterval: 2.0)

        detector.handleMove("F", isConnected: true, isCalibrated: true)
        detector.handleMove("D", isConnected: true, isCalibrated: true)
        detector.evaluateBufferNow()

        #expect(mockExec.executed.isEmpty)
        #expect(detector.lastDidMatch == false)
        #expect(detector.liveBuffer.isEmpty)
    }

    @Test("Paused or uncalibrated detector ignores moves")
    func pausedOrUncalibratedIgnoresMoves() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_macros_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = MacroStore(fileURL: tempURL)
        let mockExec = MockExecutor()
        let detector = MacroDetector(store: store, executor: mockExec, idleInterval: 2.0)

        detector.handleMove("R", isConnected: true, isCalibrated: false)
        #expect(detector.liveBuffer.isEmpty)

        detector.isArmed = false
        detector.handleMove("R", isConnected: true, isCalibrated: true)
        #expect(detector.liveBuffer.isEmpty)
    }

    @Test("MacroRecorder flags duplicate existing algorithm after 2s buffer close")
    func macroRecorderDuplicateFeedback() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_macros_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = MacroStore(fileURL: tempURL)
        store.add(CubeMacro(name: "Existing", moves: ["R", "U", "R'"], action: .runShortcut(name: "X")))

        let recorder = MacroRecorder(store: store, idleInterval: 2.0)
        recorder.startListening()
        recorder.handleMove("R")
        recorder.handleMove("U")
        recorder.handleMove("R'")
        recorder.closeBufferNow()

        #expect(recorder.isBufferClosed)
        #expect(recorder.duplicateMacroName == "Existing")
    }

    @Test("CubeOrientationMapper remaps any Right and Up face turns to 3D cube orientation")
    func orientationMapperRemapping() {
        // Identity: internal R (1) and internal U (0)
        let identity = CubeOrientationMapper(rawRight: 1, rawUp: 0)
        #expect(identity == .identity)

        // Rotated 90 deg: user holds physical F (2) on their Right, physical U (0) on Top
        let rotated = CubeOrientationMapper(rawRight: 2, rawUp: 0)!
        let rightMove = GanCubeMove(face: 2, direction: 0, move: "F", serial: 1, localTimestamp: 1, cubeTimestamp: 1)
        let remappedRight = rotated.remap(rightMove)
        #expect(remappedRight.move == "R")

        let frontMove = GanCubeMove(face: 4, direction: 1, move: "L'", serial: 2, localTimestamp: 2, cubeTimestamp: 2)
        let remappedFront = rotated.remap(frontMove)
        #expect(remappedFront.move == "F'")

        // Invalid: same or opposite faces (R=1, L=4)
        #expect(CubeOrientationMapper(rawRight: 1, rawUp: 4) == nil)
        #expect(CubeOrientationMapper(rawRight: 1, rawUp: 1) == nil)
    }

    @Test("GoCube protocol decodes move frames with checksum validation")
    func goCubeMoveDecoding() {
        let driver = GoCubeProtocolDriver()
        // Frame: 0x2A, len=6, type=1 (move), axis=2 (axisPerm[2]=0=U), dir=0, checksum, 0x0D, 0x0A
        // axisByte = (2 << 1) | 0 = 4, dirByte = 0
        var frame: [UInt8] = [0x2A, 0x06, 0x01, 0x04, 0x00, 0x00, 0x0D, 0x0A]
        let sum = frame[0...4].reduce(0) { $0 + Int($1) } & 0xFF
        frame[5] = UInt8(sum)

        let events = driver.handleStateEvent(Data(frame), timestamp: 1.0, sendRawCommand: { _ in }, requestDisconnect: {})
        guard case .move(let m)? = events.first else {
            Issue.record("Expected GoCube move event")
            return
        }
        #expect(m.move == "U")
    }

    @Test("GanPacketValidator rejects invalid Gen2 event types")
    func packetValidatorRejectsGarbage() {
        let bad = Data(repeating: 0xFF, count: 20)
        #expect(!GanPacketValidator.isValidGen2(bad))
        #expect(!GanPacketValidator.isValidGen3(bad))
        #expect(!GanPacketValidator.isValidGen4(bad))
    }

    private func makeGen2MovePacket(serial: Int, face: Int, direction: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: 20)
        bytes[0] = UInt8((0x02 << 4) | ((serial >> 4) & 0x0F))
        bytes[1] = UInt8(((serial & 0x0F) << 4) | (face & 0x0F))
        bytes[2] = UInt8((direction & 0x01) << 7)
        return Data(bytes)
    }
}

@MainActor
private final class MockExecutor: MacroActionExecuting {
    var executed: [MacroAction] = []
    func execute(_ action: MacroAction) {
        executed.append(action)
    }
    func execute(_ actions: [MacroAction]) {
        executed.append(contentsOf: actions)
    }
}
