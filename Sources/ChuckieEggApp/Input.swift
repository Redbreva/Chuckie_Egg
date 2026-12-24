import AppKit
import BBCController
import ChuckieEggCore
import GameController
import simd

typealias ControlMode = BBCControlMode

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

final class InputManager {
    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    let controllerMonitor = BBCControllerMonitor()
    private(set) var controllerEnabled = false

    var hasController: Bool { controllerMonitor.hasController }
    var controllerBattery: BBCControllerBattery? { controllerMonitor.battery }

    func updateControllerFeedback(duckLoose: Bool, clockFrozen: Bool, lowTime: Bool, active: Bool, time: Double) {
        guard controllerEnabled else { return }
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
        controllerMonitor.setLightColor(col)
    }

    func playDeathRumble() {
        guard controllerEnabled else { return }
        controllerMonitor.playRumble(
            impactIntensity: 0.95,
            impactSharpness: 0.85,
            continuousIntensity: 0.72,
            continuousSharpness: 0.30,
            duration: 0.45,
            decayTail: false
        )
    }

    func playPickupKick(intensity: Float = 0.25, sharpness: Float = 0.8) {
        guard controllerEnabled else { return }
        controllerMonitor.playKick(intensity: intensity, sharpness: sharpness)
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

    /// Space, Return or A has just started the game, and must be let go before it does anything in it.
    func dropStartKeys() {
        for k in [K.space, K.ret] {
            keys.remove(k)
            pressedThisFrame.remove(k)
        }
        startHeld = true
    }

    private var startHeld = false
    private func padA(_ isPressed: Bool) -> Bool {
        if !isPressed { startHeld = false }
        return isPressed && !startHeld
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
        controllerMonitor.syncStandardEdges()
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
        if controllerEnabled && controllerMonitor.consumePauseEdge() {
            paused = true
        }
        return paused
    }

    func consumeBack() -> Bool {
        var back = consumePress(K.esc)
        if controllerEnabled && controllerMonitor.consumeBackEdge() {
            back = true
        }
        return back
    }

    func consumeStart() -> Bool {
        var go = consumePress(K.space) || consumePress(K.ret)
        if controllerEnabled && controllerMonitor.consumeStartEdge() {
            go = true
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
        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
            let x = pad.leftThumbstick.xAxis.value
            let y = pad.leftThumbstick.yAxis.value
            let ax = abs(x), ay = abs(y)
            let allowH = ax > 0.28 && !(ay > 0.50 && ax < ay * 0.45)
            let allowV = ay > 0.28 && !(ax > 0.50 && ay < ax * 0.45)
            if (allowH && x < 0) || pad.dpad.left.isPressed { state.left = true }
            if (allowH && x > 0) || pad.dpad.right.isPressed { state.right = true }
            if (allowV && y > 0) || pad.dpad.up.isPressed { state.up = true }
            if (allowV && y < 0) || pad.dpad.down.isPressed { state.down = true }
            if padA(pad.buttonA.isPressed) || pad.buttonB.isPressed || pad.rightTrigger.value > 0.25 || pad.rightShoulder.isPressed {
                state.jump = true
            }
        }
        pressedThisFrame.removeAll()
        return state
    }
}
