import AppKit
import ChuckieEggCore
import CoreHaptics
import GameController
import simd

enum ControlMode: String, CaseIterable {
    case keys, joystick

    var title: String {
        switch self {
        case .keys: return "KEYS"
        case .joystick: return "JOYSTICK"
        }
    }
}

enum K {
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
    static let a: UInt16 = 0
    static let s: UInt16 = 1
    static let d: UInt16 = 2
    static let w: UInt16 = 13
    static let z: UInt16 = 6
    static let j: UInt16 = 38
    static let p: UInt16 = 35
    static let m: UInt16 = 46
    static let space: UInt16 = 49
    static let ret: UInt16 = 36
    static let esc: UInt16 = 53
    static let del: UInt16 = 51
    static let shift: UInt16 = 56
    static let ctrl: UInt16 = 59
}

struct ControllerBatteryStatus: Equatable {
    let percent: Int      // 0...100
    let isCharging: Bool
    var isLow: Bool { !isCharging && percent <= 20 }
}

final class InputManager {
    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    private(set) var controllerEnabled = false
    private var controller: GCController?
    private var haptics: CHHapticEngine?
    private var prevButtons: [String: Bool] = [:]
    private var lastLight = SIMD3<Float>(-1, -1, -1)

    func updateControllerFeedback(duckLoose: Bool, clockFrozen: Bool, lowTime: Bool, active: Bool, time: Double) {
        guard controllerEnabled, let c = controller, let light = c.light else { return }
        let col: SIMD3<Float>
        if !active {
            col = SIMD3(1.0, 0.72, 0.22)
        } else if (duckLoose || lowTime) && Int(time * 5.0) % 2 == 0 {
            col = SIMD3(1.0, 0.14, 0.08)
        } else if clockFrozen {
            col = SIMD3(0.22, 0.88, 1.0)
        } else {
            col = SIMD3(1.0, 0.76, 0.18)
        }
        if simd_distance(col, lastLight) > 0.05 {
            light.color = GCColor(red: col.x, green: col.y, blue: col.z)
            lastLight = col
        }
    }

    init() {
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        GCController.shouldMonitorBackgroundEvents = false
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        pickController()
    }

    private func pickController() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        let pick = GCController.current.flatMap { c in pads.contains(c) ? c : nil } ?? pads.first
        if pick !== controller {
            controller = pick
            prevButtons.removeAll()
            lastLight = SIMD3<Float>(-1, -1, -1)
            setupHaptics()
        }
    }

    private func ensureController() {
        if controller == nil { pickController() }
    }

    var hasController: Bool {
        if let c = controller {
            if !GCController.controllers().contains(where: { $0 === c }) {
                pickController()
            }
        } else {
            pickController()
        }
        return controller != nil
    }

    var controllerBattery: ControllerBatteryStatus? {
        guard hasController, let bat = controller?.battery,
              bat.batteryState != .unknown, bat.batteryLevel >= 0 else {
            return nil
        }
        let pct = max(0, min(100, Int((bat.batteryLevel * 100.0).rounded())))
        let charging = (bat.batteryState == .charging || bat.batteryState == .full)
        return ControllerBatteryStatus(percent: pct, isCharging: charging)
    }

    private func setupHaptics() {
        haptics?.stop()
        haptics = nil
        guard let c = controller,
              let h = c.haptics?.createEngine(withLocality: .default) ?? c.haptics?.createEngine(withLocality: .handles) else {
            return
        }
        h.isAutoShutdownEnabled = false
        h.resetHandler = { [weak h] in try? h?.start() }
        do { try h.start(); haptics = h } catch { haptics = nil }
    }

    func playDeathRumble() {
        guard controllerEnabled else { return }
        ensureController()
        if haptics == nil { setupHaptics() }
        guard let h = haptics else { return }
        try? h.start()
        let hit = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.95),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.85),
        ], relativeTime: 0)
        let buzz = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.72),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.30),
        ], relativeTime: 0.04, duration: 0.45)
        guard let pat = try? CHHapticPattern(events: [hit, buzz], parameters: []),
              let pl = try? h.makePlayer(with: pat) else { return }
        try? pl.start(atTime: CHHapticTimeImmediate)
    }

    func playPickupKick(intensity: Float = 0.25, sharpness: Float = 0.8) {
        guard controllerEnabled, let h = haptics else { return }
        let e = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: 0)
        if let pat = try? CHHapticPattern(events: [e], parameters: []), let pl = try? h.makePlayer(with: pat) {
            try? pl.start(atTime: CHHapticTimeImmediate)
        }
    }

    private func edge(_ key: String, _ now: Bool) -> Bool {
        let was = prevButtons[key] ?? false
        prevButtons[key] = now
        return now && !was
    }

    func setDevices(controller enable: Bool) {
        controllerEnabled = enable
    }

    func keyDown(_ code: UInt16, characters: String?) {
        if !keys.contains(code) { pressedThisFrame.insert(code) }
        keys.insert(code)
        if let chars = characters { typedCharacters.append(contentsOf: chars) }
    }

    func keyUp(_ code: UInt16) { keys.remove(code) }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        if flags.contains(.shift) {
            if !keys.contains(K.shift) { pressedThisFrame.insert(K.shift) }
            keys.insert(K.shift)
        } else {
            keys.remove(K.shift)
        }
        if flags.contains(.control) {
            if !keys.contains(K.ctrl) { pressedThisFrame.insert(K.ctrl) }
            keys.insert(K.ctrl)
        } else {
            keys.remove(K.ctrl)
        }
    }

    func clearAll() {
        keys.removeAll()
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
    }

    func clearFramePresses() {
        pressedThisFrame.removeAll()
    }

    func syncControllerEdges() {
        guard let pad = controller?.extendedGamepad else { return }
        prevButtons["a"] = pad.buttonA.isPressed
        prevButtons["b"] = pad.buttonB.isPressed
        prevButtons["menu"] = pad.buttonMenu.isPressed
        prevButtons["options"] = (pad.buttonOptions?.isPressed == true)
    }

    func consumePress(_ code: UInt16) -> Bool {
        if pressedThisFrame.contains(code) {
            pressedThisFrame.remove(code)
            return true
        }
        return false
    }

    func consumeTyped() -> [Character] {
        defer { typedCharacters.removeAll() }
        return typedCharacters
    }

    func consumePause() -> Bool {
        var paused = consumePress(K.esc) || consumePress(K.p)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad {
                if edge("menu", pad.buttonMenu.isPressed) || edge("options", pad.buttonOptions?.isPressed == true) {
                    paused = true
                }
            }
        }
        return paused
    }

    func consumeBack() -> Bool {
        var back = consumePress(K.esc)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad, edge("b", pad.buttonB.isPressed) {
                back = true
            }
        }
        return back
    }

    func consumeStart() -> Bool {
        var go = consumePress(K.space) || consumePress(K.ret)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad, edge("a", pad.buttonA.isPressed) {
                go = true
            }
        }
        return go
    }

    func pollGameInput() -> InputState {
        var state = InputState(
            left: keys.contains(K.left) || keys.contains(K.a),
            right: keys.contains(K.right) || keys.contains(K.d),
            up: keys.contains(K.up) || keys.contains(K.w),
            down: keys.contains(K.down) || keys.contains(K.s),
            jump: keys.contains(K.space) || keys.contains(K.ret) || keys.contains(K.z) || keys.contains(K.j) || keys.contains(K.shift) || keys.contains(K.ctrl)
        )
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad {
                let x = pad.leftThumbstick.xAxis.value
                let y = pad.leftThumbstick.yAxis.value
                let ax = abs(x), ay = abs(y)
                let allowH = ax > 0.28 && !(ay > 0.50 && ax < ay * 0.45)
                let allowV = ay > 0.28 && !(ax > 0.50 && ay < ax * 0.45)
                if (allowH && x < 0) || pad.dpad.left.isPressed { state.left = true }
                if (allowH && x > 0) || pad.dpad.right.isPressed { state.right = true }
                if (allowV && y > 0) || pad.dpad.up.isPressed { state.up = true }
                if (allowV && y < 0) || pad.dpad.down.isPressed { state.down = true }
                if pad.buttonA.isPressed || pad.buttonB.isPressed || pad.rightTrigger.value > 0.25 || pad.rightShoulder.isPressed {
                    state.jump = true
                }
            }
        }
        pressedThisFrame.removeAll()
        return state
    }
}
