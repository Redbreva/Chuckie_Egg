import AppKit
import ChuckieEggCore
import simd

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
    func updateDisplayModeMenu()
}

final class GameScene {
    enum Page { case scores, controls, briefing }

    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let game: ChuckieEggGame
    let fx = EffectsManager()
    weak var host: GameSceneHost?

    var displayMode: DisplayMode = .modern {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
            host?.updateDisplayModeMenu()
        }
    }
    enum ControllerPauseBanner { case none, disconnected, reconnected }
    private var controllerBanner: ControllerPauseBanner = .none
    private var preferredJoystick: Bool
    private var lowBatteryToastTimer: Double = 0
    private var lowBatteryToastPercent: Int = 0
    private var nextBatteryCheckAt: Double = 0
    private let lowBatteryRepeatInterval: Double = 90.0
    private let lowBatteryToastDuration: Double = 4.5

    var controlMode: ControlMode {
        didSet {
            input.setDevices(controller: controlMode == .joystick)
        }
    }

    private func setUserControlMode(_ mode: ControlMode) {
        preferredJoystick = (mode == .joystick)
        UserDefaults.standard.set(mode.rawValue, forKey: "controlMode")
        controlMode = mode
        controllerBanner = .none
        if mode == .joystick {
            checkControllerBattery(force: true)
        } else {
            lowBatteryToastTimer = 0
        }
    }

    private func checkControllerBattery(force: Bool) {
        guard controlMode == .joystick else {
            lowBatteryToastTimer = 0
            return
        }
        if let bat = input.controllerBattery, bat.isLow {
            if force || animTime >= nextBatteryCheckAt {
                lowBatteryToastPercent = bat.percent
                lowBatteryToastTimer = lowBatteryToastDuration
                nextBatteryCheckAt = animTime + lowBatteryRepeatInterval
            }
        } else {
            lowBatteryToastTimer = 0
            nextBatteryCheckAt = animTime + 15.0
        }
    }
    var playerCount: Int = 1 {
        didSet { UserDefaults.standard.set(playerCount, forKey: "playerCount") }
    }

    var activePage: Page?
    var stripHover: Int?
    var hostViewSize: CGSize = FrameLayout.logical
    var stripRect: CGRect = FrameLayout.fit(FrameLayout.logical).strip

    private var nameBuffer: String = ""
    var animTime: Double = 0
    private var lastDisplayTick: Int = -1
    private var prevHarryState: HarryState = .onWall

    // Exact BBC Micro MODE 2 linear colours
    static let bbcBlack   = color(0, 0, 0, 1)
    static let bbcYellow  = color(1, 1, 0, 1)
    static let bbcMagenta = color(1, 0, 1, 1)
    static let bbcGreen   = color(0, 1, 0, 1)
    static let bbcCyan    = color(0, 1, 1, 1)
    static let bbcWhite   = color(1, 1, 1, 1)
    static let bbcRed     = color(1, 0, 0, 1)

    // Fixed BBC 4:3 picture layout inside 1024 x 768
    static let picW: Float = 1024
    static let picH: Float = 768
    static let topBandH: Float = 44
    static let bottomBandH: Float = 24

    // Map authentic 160x256 MODE 2 board (y=0..228 playfield) cleanly into [82..942] x [28..720]
    static let boardScaleX: Float = 5.375
    static let boardScaleY: Float = 2.86
    static let boardOriginX: Float = 82
    static let boardOriginY: Float = 28

    init(renderer: Renderer, audio: AudioEngine, input: InputManager, game: ChuckieEggGame = ChuckieEggGame()) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        self.game = game

        let savedCtrl = UserDefaults.standard.string(forKey: "controlMode")
        self.preferredJoystick = (savedCtrl == ControlMode.joystick.rawValue)
        var initialCtrl = savedCtrl.flatMap(ControlMode.init(rawValue:)) ?? .keys
        if initialCtrl == .joystick && !input.hasController {
            initialCtrl = .keys
        }
        self.controlMode = initialCtrl
        input.setDevices(controller: initialCtrl == .joystick)

        if UserDefaults.standard.object(forKey: "displayMode") != nil {
            let dm = UserDefaults.standard.integer(forKey: "displayMode")
            self.displayMode = DisplayMode(rawValue: dm) ?? .modern
        } else {
            self.displayMode = .modern
        }

        let savedPlayers = UserDefaults.standard.integer(forKey: "playerCount")
        self.playerCount = (1...4).contains(savedPlayers) ? savedPlayers : 1
        if self.controlMode == .joystick {
            checkControllerBattery(force: true)
        }
    }

    // MARK: Coordinate Helpers

    /// Convert BBC pixel (x: 0..160, yTop: 0..255 upward) into 1024x768 picture center rect.
    static func bbcRect(x: Int, yTop: Int, w: Int, h: Int) -> (cx: Float, cy: Float, pw: Float, ph: Float) {
        let pw = Float(w) * boardScaleX
        let ph = Float(h) * boardScaleY
        let left = boardOriginX + Float(x) * boardScaleX
        let top = boardOriginY + Float(yTop) * boardScaleY
        return (left + pw * 0.5, top - ph * 0.5, pw, ph)
    }

    static func cellCenter(x: Int, y: Int) -> SIMD2<Float> {
        let r = bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
        return SIMD2(r.cx, r.cy)
    }

    // MARK: BBC Function-Key Strip

    func stripKeys() -> [StripKey] {
        let isTitle = (game.phase == .title)
        let isPaused = (game.phase == .paused)
        let isPlaying = (game.phase == .playing || game.phase == .getReady || game.phase == .bonusCount || game.phase == .harryDying)

        let f1Label = isPaused ? "RESUME" : (isPlaying ? "PLAYING" : "PLAY")
        let f1State: StripKey.State = isPlaying ? .on : ((isTitle || isPaused) ? .normal : .dim)
        let f2State: StripKey.State = isPaused ? .on : (game.phase == .playing ? .normal : .dim)
        let f3State: StripKey.State = audio.soundEnabled ? .on : .normal
        let f4State: StripKey.State = audio.musicEnabled ? .on : .normal
        let f5State: StripKey.State = isTitle ? (activePage == .scores ? .on : .normal) : .dim
        let f6State: StripKey.State = isTitle ? (activePage == .controls ? .on : .normal) : .dim
        let f7State: StripKey.State = isTitle ? (activePage == .briefing ? .on : .normal) : .dim
        let f8Available = (isTitle || isPaused) && input.hasController
        let f8State: StripKey.State = f8Available ? (controlMode == .joystick ? .on : .normal) : .dim
        let f9State: StripKey.State = isTitle ? .normal : .dim
        let f11State: StripKey.State = isTitle ? .dim : .normal
        let f12State: StripKey.State = (displayMode == .modern) ? .on : .normal

        return [
            StripKey(label: "F1", title: f1Label, state: f1State),
            StripKey(label: "F2", title: "PAUSE", status: isPaused ? "ON" : "", state: f2State),
            StripKey(label: "F3", title: "SOUND", status: audio.soundEnabled ? "ON" : "OFF", state: f3State),
            StripKey(label: "F4", title: "MUSIC", status: audio.musicEnabled ? "ON" : "OFF", state: f4State),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controlMode.title, state: f8State),
            StripKey(label: "F9", title: "PLAYERS", status: "\(playerCount)P", state: f9State),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            (isPlaying || isPaused)
                ? StripKey(label: "F11", title: "END GAME", status: "TITLE", state: f11State)
                : StripKey(label: "F11", title: "TITLE", state: f11State),
            StripKey(label: "F12", title: "HI-RES", status: displayMode == .modern ? "ON" : "BBC", state: f12State),
        ]
    }

    func cycleDisplayMode() {
        displayMode = (displayMode == .modern) ? .micro : .modern
    }

    func pressKey(_ n: Int) {
        switch n {
        case 1:
            if game.phase == .title {
                activePage = nil
                controllerBanner = .none
                fx.clear()
                game.startNewGame(playerCount: playerCount)
                input.clearFramePresses()
                input.syncControllerEdges()
            } else if game.phase == .paused {
                controllerBanner = .none
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 2:
            if game.phase == .playing || game.phase == .paused {
                if game.phase == .paused { controllerBanner = .none }
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 3:
            audio.soundEnabled.toggle()
        case 4:
            audio.musicEnabled.toggle()
        case 5:
            if game.phase == .title { activePage = (activePage == .scores) ? nil : .scores }
        case 6:
            if game.phase == .title { activePage = (activePage == .controls) ? nil : .controls }
        case 7:
            if game.phase == .title { activePage = (activePage == .briefing) ? nil : .briefing }
        case 8:
            if (game.phase == .title || game.phase == .paused) && input.hasController {
                setUserControlMode((controlMode == .keys) ? .joystick : .keys)
            }
        case 9:
            if game.phase == .title {
                playerCount = (playerCount % 4) + 1
            }
        case 10:
            host?.toggleFullScreen()
        case 11:
            if game.phase != .title {
                activePage = nil
                controllerBanner = .none
                nameBuffer = ""
                fx.clear()
                game.abandonToHighScoreOrTitle()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 12:
            cycleDisplayMode()
        default:
            break
        }
    }

    func pauseIfPlaying() {
        if game.phase == .playing {
            game.togglePause()
            input.syncControllerEdges()
        }
    }

    // MARK: Update Loop

    func update(dt: Double, into frame: FrameData) {
        animTime += dt
        if lowBatteryToastTimer > 0 {
            lowBatteryToastTimer = max(0, lowBatteryToastTimer - dt)
        }
        if controlMode == .joystick && !input.hasController {
            controlMode = .keys
            lowBatteryToastTimer = 0
            if game.phase == .playing {
                game.togglePause()
                controllerBanner = .disconnected
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        } else if preferredJoystick && controlMode == .keys && input.hasController {
            controlMode = .joystick
            input.syncControllerEdges()
            checkControllerBattery(force: true)
            if game.phase == .paused && controllerBanner == .disconnected {
                controllerBanner = .reconnected
            }
        }
        input.setDevices(controller: controlMode == .joystick)
        if controlMode == .joystick && (game.phase == .playing || game.phase == .title) {
            checkControllerBattery(force: false)
        }

        for (code, fNum) in KeyStrip.fKeyCodes {
            if input.consumePress(code) { pressKey(fNum) }
        }
        if game.phase != .highScoreEntry {
            if input.consumePress(K.m) { audio.soundEnabled.toggle() }
            if input.consumePress(5) { cycleDisplayMode() } // G shortcut
        }

        switch game.phase {
        case .title:
            if activePage != nil {
                if input.consumeBack() { activePage = nil }
                _ = input.consumeTyped()
                _ = input.pollGameInput()
            } else if input.consumeStart() {
                activePage = nil
                controllerBanner = .none
                fx.clear()
                game.startNewGame(playerCount: playerCount)
                input.clearFramePresses()
                input.syncControllerEdges()
            } else {
                _ = input.consumeTyped()
                _ = input.pollGameInput()
            }
        case .paused:
            if input.consumePause() || input.consumeStart() || input.consumeBack() {
                controllerBanner = .none
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
            _ = input.consumeTyped()
            _ = input.pollGameInput()
        case .highScoreEntry:
            handleHighScoreTyping()
        case .gameOver:
            if input.consumeStart() {
                fx.clear()
                game.returnToTitle()
                input.clearAll()
                input.syncControllerEdges()
            }
            _ = input.consumeTyped()
        default:
            if input.consumePause() {
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            } else {
                let state = input.pollGameInput()
                game.advance(dt: dt, input: state)
            }
            _ = input.consumeTyped()
        }

        if game.phase != .paused {
            fx.update(dt: dt)
        }

        // Dust puffs on jump takeoff & landing
        let hFeetPos = SIMD2<Float>(
            Self.boardOriginX + Float(game.harryX + 4) * Self.boardScaleX,
            Self.boardOriginY + Float(game.harryY - 16) * Self.boardScaleY
        )
        if prevHarryState != .inJump && game.harryState == .inJump {
            fx.spawnDustPuff(at: hFeetPos)
        } else if (prevHarryState == .inJump || prevHarryState == .falling) && game.harryState == .onWall {
            fx.spawnDustPuff(at: hFeetPos)
        }
        prevHarryState = game.harryState

        let snap = game.snapshot
        input.updateControllerFeedback(
            duckLoose: snap.duckLoose,
            clockFrozen: snap.clockStopped,
            lowTime: snap.timer < 150,
            active: (game.phase == .playing),
            time: animTime
        )
        audio.updateContext(
            phase: game.phase,
            duckLoose: snap.duckLoose,
            lowTime: snap.timer < 150,
            clockFrozen: snap.clockStopped,
            hiRes: displayMode == .modern
        )

        if game.tickCount != lastDisplayTick {
            lastDisplayTick = game.tickCount
            let events = game.consumeAudioEvents()
            let pickups = game.consumePickupEvents()
            for pk in pickups {
                let pos = Self.cellCenter(x: pk.x, y: pk.y)
                if pk.kind == .egg {
                    fx.spawnEggBurst(at: pos, points: pk.points)
                } else {
                    fx.spawnGrainBurst(at: pos)
                }
            }
            if events.contains(.deadTune) {
                let hr = Self.bbcRect(x: game.harryX, yTop: game.harryY, w: 8, h: 16)
                fx.spawnDeathExplosion(at: SIMD2(hr.cx, hr.cy))
                input.playDeathRumble()
            } else if events.contains(.egg) {
                input.playPickupKick(intensity: 0.28, sharpness: 0.85)
            } else if events.contains(.grain) {
                input.playPickupKick(intensity: 0.18, sharpness: 0.7)
            } else if events.contains(.extraLife) {
                fx.spawnExtraLifeFlash()
                input.playPickupKick(intensity: 0.5, sharpness: 0.6)
            }
            audio.play(events: events)
        }

        buildFrame(into: frame)
    }

    private func handleHighScoreTyping() {
        for ch in input.consumeTyped() {
            if ch == "\r" || ch == "\n" {
                game.submitHighScore(name: nameBuffer)
                nameBuffer = ""
                input.clearAll()
                input.syncControllerEdges()
                return
            }
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == " " || ch == "-" || ch == "&" || ch == ".") && nameBuffer.count < 12 {
                nameBuffer.append(ch.uppercased())
            }
        }
        if input.consumePress(K.del) && !nameBuffer.isEmpty { nameBuffer.removeLast() }
        if input.consumePress(K.esc) || input.consumePress(K.ret) {
            game.submitHighScore(name: nameBuffer)
            nameBuffer = ""
            input.clearAll()
            input.syncControllerEdges()
            return
        }
        input.clearFramePresses()
    }

    // MARK: Frame Assembly

    func buildFrame(into frame: FrameData) {
        frame.reset()
        frame.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        frame.worldXform = SIMD4<Float>(0, 0, 1.0 / Self.picW, 1.0 / Self.picH)
        frame.hudXform = frame.worldXform
        frame.overlayXform = SIMD4<Float>(0, 0, 1.0 / Float(max(1, hostViewSize.width)), 1.0 / Float(max(1, hostViewSize.height)))

        var world = SpriteBatch(atlas: renderer.atlas)
        var additive = SpriteBatch(atlas: renderer.atlas)
        var hudSprites = SpriteBatch(atlas: renderer.atlas)
        var hud = SpriteBatch(atlas: renderer.atlas)

        let hiRes = (displayMode == .modern)

        if hiRes {
            frame.backdrop = makeBackdropUniforms()
            let sh = fx.shakeOffset(time: animTime)
            frame.composite = CompositeUniforms(
                flash: SIMD4(fx.flashColor.x, fx.flashColor.y, fx.flashColor.z, fx.flashStrength),
                shake: SIMD4(sh.x, sh.y, 0.42, 0.32)
            )
        } else {
            world.rect(x: 0, y: 0, w: Self.picW, h: Self.picH, color: Self.bbcBlack)
        }

        switch game.phase {
        case .title:
            if hiRes {
                if let page = activePage {
                    drawPage(page, hiRes: true, into: &hud, sprites: &hudSprites)
                } else {
                    drawHiResTitleOverlay(into: &world, additive: &additive, hud: &hud)
                }
            } else {
                if let page = activePage {
                    drawPage(page, hiRes: false, into: &hud, sprites: &hudSprites)
                } else {
                    drawBBCTitleOverlay(into: &hud, sprites: &hudSprites)
                }
            }
            drawScoreLine(hiRes: hiRes, into: &hud)
        case .getReady:
            if hiRes {
                drawHiResWorld(into: &world, additive: &additive, hud: &hud)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(hiRes: hiRes, into: &hud)
            drawBottomHUD(hiRes: hiRes, into: &hud, sprites: &hudSprites)
            drawCard(x: 272, y: 310, w: 480, h: 140, hiRes: hiRes, into: &hud)
            hud.text("GET READY", x: Self.picW * 0.5, y: 392, size: 32, style: .title, align: .center, color: Self.bbcYellow)
            hud.text("PLAYER \(game.activePlayer + 1)  ·  LEVEL \(game.levelIndex + 1)", x: Self.picW * 0.5, y: 344, size: 20, style: .micro, align: .center, color: hiRes ? color(0.65, 0.92, 1.0) : Self.bbcMagenta)
        case .paused:
            if hiRes {
                drawHiResWorld(into: &world, additive: &additive, hud: &hud)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(hiRes: hiRes, into: &hud)
            drawBottomHUD(hiRes: hiRes, into: &hud, sprites: &hudSprites)
            drawPausedOverlay(hiRes: hiRes, into: &hud)
        case .highScoreEntry:
            drawHighScoreEntry(hiRes: hiRes, into: &hud)
            drawScoreLine(hiRes: hiRes, into: &hud)
        case .gameOver:
            if hiRes {
                drawHiResWorld(into: &world, additive: &additive, hud: &hud)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(hiRes: hiRes, into: &hud)
            drawBottomHUD(hiRes: hiRes, into: &hud, sprites: &hudSprites)
            drawCard(x: 262, y: 274, w: 500, h: 196, hiRes: hiRes, into: &hud)
            hud.text("GAME OVER", x: Self.picW * 0.5, y: 396, size: 36, style: .title, align: .center, color: Self.bbcYellow)
            hud.text(String(format: "SCORE %06d", game.currentPlayer.score), x: Self.picW * 0.5, y: 344, size: 22, style: .micro, align: .center, color: Self.bbcCyan)
            hud.text("PRESS SPACE, F1 OR ✕ / A FOR TITLE", x: Self.picW * 0.5, y: 302, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
        default:
            if hiRes {
                drawHiResWorld(into: &world, additive: &additive, hud: &hud)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(hiRes: hiRes, into: &hud)
            drawBottomHUD(hiRes: hiRes, into: &hud, sprites: &hudSprites)
        }

        if lowBatteryToastTimer > 0 {
            drawLowBatteryPopup(hiRes: hiRes, into: &hud)
        }

        frame.world = world.items
        frame.worldAdditive = additive.items
        frame.hudSprites = hudSprites.items
        frame.hud = hud.items

        var overlay = SpriteBatch(atlas: renderer.atlas)
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    private func makeBackdropUniforms() -> BackdropUniforms {
        var u = BackdropUniforms()
        let mood = Float(game.roundNumber % 4)
        u.params = SIMD4(Float(animTime), mood, game.duck.loose ? 1.0 : 0.0, game.clockStopTimer > 0 ? 1.0 : 0.0)
        u.res = SIMD4(Self.picW, Self.picH, Self.bottomBandH, Self.topBandH)

        // Two warm hanging barn lanterns symmetrically framing the central loft (clear of birdcage!)
        u.setLight(0, pos: SIMD4(356, 668, 220, 1), col: SIMD4(0.95, 0.58, 0.18, 1))
        u.setLight(1, pos: SIMD4(668, 668, 220, 1), col: SIMD4(0.95, 0.58, 0.18, 1))

        if game.phase != .title {
            // Harry warm rim halo
            let hr = Self.bbcRect(x: game.harryX, yTop: game.harryY, w: 8, h: 16)
            u.setLight(2, pos: SIMD4(hr.cx, hr.cy, 150, 1), col: SIMD4(0.55, 0.42, 0.22, 1))
            // Mother Duck warm-amber / danger aura
            let dr = Self.bbcRect(x: game.duck.x, yTop: game.duck.y, w: 16, h: 24)
            let dCol: SIMD4<Float> = game.duck.loose ? SIMD4(1.0, 0.34, 0.12, 1) : SIMD4(0.75, 0.55, 0.16, 1)
            u.setLight(3, pos: SIMD4(dr.cx, dr.cy, 175, 1), col: dCol)
        }
        return u
    }

    // MARK: 2027 PS5 Hi-Res Playfield

    private func drawHiResWorld(into b: inout SpriteBatch, additive: inout SpriteBatch, hud: inout SpriteBatch) {
        let t = Float(animTime)

        // Hanging glowing brass barn lanterns along top rafter
        for lx: Float in [356, 668] {
            let sway = sinf(t * 1.4 + lx * 0.02) * 3.0
            let cy: Float = 668
            b.segment("white", from: SIMD2(lx, 722), to: SIMD2(lx + sway, cy + 16), thickness: 2.5, color: color(0.18, 0.14, 0.10))
            b.rect(x: lx + sway - 12, y: cy + 11, w: 24, h: 6, color: color(0.68, 0.48, 0.18))
            b.rect(x: lx + sway - 9, y: cy - 12, w: 18, h: 24, color: color(1.0, 0.80, 0.32, 1, intensity: 1.55))
            b.rect(x: lx + sway - 12, y: cy - 15, w: 24, h: 5, color: color(0.56, 0.38, 0.14))
            additive.sprite("dot", x: lx + sway, y: cy, w: 120, h: 120, color: glow(color(1.0, 0.68, 0.22, 1), 0.38))
        }

        // 1. Connected 3D beveled mossy-stone & oak timber platforms
        for y in 0..<25 {
            var x = 0
            while x < 20 {
                if (game.readBoard(x: x, y: y) & 1) != 0 {
                    let x0 = x
                    while x + 1 < 20 && (game.readBoard(x: x + 1, y: y) & 1) != 0 { x += 1 }
                    let r0 = Self.bbcRect(x: x0 * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    let r1 = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    let left = r0.cx - r0.pw * 0.5
                    let width = (r1.cx + r1.pw * 0.5) - left
                    let bottom = r0.cy - r0.ph * 0.5
                    let height = r0.ph

                    // Soft cast underside shadow
                    b.rect(x: left + 3, y: bottom - 7, w: width, h: 8, color: color(0.02, 0.01, 0.005, 0.52))
                    // Heavy oak lower timber beam
                    b.rect(x: left, y: bottom, w: width, h: 6, color: color(0.24, 0.14, 0.07))
                    // Dressed cut stone body
                    b.rect(x: left, y: bottom + 6, w: width, h: height - 11, color: color(0.36, 0.33, 0.29))
                    // Masonry vertical joints & stone variation
                    for cx in x0...x {
                        let cr = Self.bbcRect(x: cx * 8, yTop: y * 8 + 7, w: 8, h: 8)
                        let shade = 0.88 + 0.20 * Float(((cx * 17 + y * 31) % 7)) / 6.0
                        b.rect(x: cr.cx - cr.pw * 0.5 + 1.5, y: bottom + 6, w: cr.pw - 3, h: height - 11, color: color(0.39 * shade, 0.35 * shade, 0.30 * shade))
                    }
                    // Lush sunlit moss-green top lip
                    b.rect(x: left - 1, y: bottom + height - 6, w: width + 2, h: 5, color: color(0.24, 0.56, 0.19))
                    b.rect(x: left - 1, y: bottom + height - 2, w: width + 2, h: 2.5, color: color(0.58, 0.88, 0.30))
                }
                x += 1
            }
        }

        // 2. Handcrafted rosewood-oak ladders with 3D cylindrical rungs
        for x in 0..<20 {
            var y = 0
            while y < 25 {
                if (game.readBoard(x: x, y: y) & 2) != 0 {
                    let y0 = y
                    while y + 1 < 25 && (game.readBoard(x: x, y: y + 1) & 2) != 0 { y += 1 }
                    let rBot = Self.bbcRect(x: x * 8, yTop: y0 * 8 + 7, w: 8, h: 8)
                    let rTop = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    let lx = rBot.cx
                    let botY = rBot.cy - rBot.ph * 0.5
                    let topY = rTop.cy + rTop.ph * 0.5
                    let railOff: Float = 15.5
                    let totalH = topY - botY

                    // Subtle ladder shadow on barn wall
                    b.rect(x: lx - railOff + 3, y: botY, w: 6, h: totalH, color: color(0, 0, 0, 0.35))
                    b.rect(x: lx + railOff - 1, y: botY, w: 6, h: totalH, color: color(0, 0, 0, 0.35))

                    // Shaded vertical oak rails
                    b.rect(x: lx - railOff - 3, y: botY, w: 6.5, h: totalH, color: color(0.46, 0.25, 0.11))
                    b.rect(x: lx - railOff - 1.5, y: botY, w: 2.2, h: totalH, color: color(0.72, 0.46, 0.22))
                    b.rect(x: lx + railOff - 3, y: botY, w: 6.5, h: totalH, color: color(0.46, 0.25, 0.11))
                    b.rect(x: lx + railOff - 1.5, y: botY, w: 2.2, h: totalH, color: color(0.72, 0.46, 0.22))

                    // Evenly spaced 3D wooden rungs + brass rivets
                    var ry = botY + 8
                    while ry < topY - 4 {
                        b.rect(x: lx - railOff + 1, y: ry - 2.5, w: railOff * 2 - 2, h: 5.5, color: color(0.56, 0.33, 0.14))
                        b.rect(x: lx - railOff + 1, y: ry + 1.0, w: railOff * 2 - 2, h: 1.8, color: color(0.84, 0.58, 0.28))
                        b.rect(x: lx - railOff - 1, y: ry - 1.5, w: 3, h: 3, color: color(0.92, 0.76, 0.34))
                        b.rect(x: lx + railOff - 2, y: ry - 1.5, w: 3, h: 3, color: color(0.92, 0.76, 0.34))
                        ry += 15.5
                    }
                }
                y += 1
            }
        }

        // 3. Mechanical braided-cable pulley lifts (Levels 3-7)
        if game.hasLift {
            let lCenter = Self.bbcRect(x: game.liftX, yTop: game.liftY1, w: 16, h: 4).cx
            // Twin steel hoist cables running full height
            b.rect(x: lCenter - 32, y: Self.bottomBandH, w: 2.5, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.48, 0.52, 0.58, 0.65))
            b.rect(x: lCenter + 29.5, y: Self.bottomBandH, w: 2.5, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.48, 0.52, 0.58, 0.65))
            for ly in [game.liftY1, game.liftY2] {
                let r = Self.bbcRect(x: game.liftX, yTop: ly, w: 16, h: 4)
                let lw = r.pw + 6
                b.rect(x: r.cx - lw * 0.5, y: r.cy - 9, w: lw, h: 12, color: color(0.28, 0.16, 0.08))
                b.rect(x: r.cx - lw * 0.5 + 2, y: r.cy - 4, w: lw - 4, h: 8, color: color(0.76, 0.54, 0.20))
                b.rect(x: r.cx - lw * 0.5 + 1, y: r.cy + 2, w: lw - 2, h: 3, color: color(1.0, 0.86, 0.40))
                // Glowing amber corner marker lamps
                for ox: Float in [-lw * 0.5 + 6, lw * 0.5 - 6] {
                    additive.sprite("dot", x: r.cx + ox, y: r.cy + 1, w: 28, h: 28, color: glow(color(1.0, 0.78, 0.24, 1), 0.75))
                }
            }
        }

        // 4. Luminous bobbing Pixar golden eggs & harvest grain sheaves
        for y in 0..<25 {
            for x in 0..<20 {
                let cell = game.readBoard(x: x, y: y)
                if (cell & 4) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    let bob = sinf(t * 3.4 + Float(x) * 0.9 + Float(y) * 0.5) * 2.5
                    let pulse = 0.75 + 0.25 * sinf(t * 4.2 + Float(x))
                    additive.sprite("dot", x: r.cx, y: r.cy + bob + 2, w: 58, h: 64, color: glow(color(1.0, 0.86, 0.30, 1), 0.34 * pulse))
                    b.sprite("hires_egg", x: r.cx, y: r.cy + bob + 3, w: 25, h: 32)
                } else if (cell & 8) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    let feetY = r.cy - r.ph * 0.5
                    additive.sprite("dot", x: r.cx, y: r.cy + 4, w: 48, h: 46, color: glow(color(1.0, 0.76, 0.20, 1), 0.22))
                    b.sprite("hires_grain", x: r.cx, y: feetY + 19, w: 29, h: 40)
                }
            }
        }

        // 5. Mother Duck (giant golden-amber flapping duck, exact aspect ratio)
        let dr = Self.bbcRect(x: game.duck.x, yTop: game.duck.y, w: 16, h: 24)
        let cr = Self.bbcRect(x: ChuckieData.cageSpriteX, yTop: ChuckieData.cageSpriteY, w: 24, h: 48)
        let dRight = (game.duck.directionFlap & 2) == 0
        let dUp = (game.duck.directionFlap & 1) != 0
        if game.duck.loose {
            additive.sprite("dot", x: dr.cx, y: dr.cy, w: 158, h: 138, color: glow(color(1.0, 0.50, 0.14, 1), 0.32))
            b.sprite(dUp ? "hires_duck_up" : "hires_duck_down", x: dr.cx, y: dr.cy + 2, w: dUp ? 104 : 112, h: dUp ? 96 : 91, flipX: !dRight)
        } else {
            b.sprite(dUp ? "hires_duck_up" : "hires_duck_down", x: cr.cx, y: cr.cy - 6, w: dUp ? 84 : 92, h: dUp ? 78 : 75, flipX: !dRight)
        }

        // 6. Ornate wrought-iron & oak birdcage (drawn OVER caged duck so bars show cleanly!)
        b.sprite("hires_cage", x: cr.cx, y: cr.cy + 8, w: 112, h: 170)

        // 7. Quirky turquoise ostrich-hens (feet planted directly onto platform top, fluid 4-phase walk & back-view climb!)
        for ch in game.chickens {
            let idx = max(0, min(9, ch.spriteIndex))
            let r = Self.bbcRect(x: ch.x, yTop: ch.y, w: 8, h: 20)
            let feetY = r.cy - r.ph * 0.5
            let spriteName: String
            let flipX: Bool
            var drawW: Float
            var drawH: Float
            var bob: Float = 0
            var rot: Float = 0
            switch idx {
            case 2, 3:
                let phase = abs(ch.x) % 8
                let walkB = (phase >= 4)
                spriteName = walkB ? "hires_hen_walk1" : "hires_hen_walk0"
                flipX = true
                drawW = walkB ? 61 : 46; drawH = 68
                switch phase {
                case 0, 1: drawH *= 0.97; bob = 0
                case 2, 3: drawW *= 0.97; drawH *= 1.03; bob = 2.6; rot = 0.045
                case 4, 5: bob = 1.6; rot = 0.055
                default:   drawH *= 0.98; bob = 0.4; rot = 0.02
                }
            case 4, 5:
                // Back-view climbing ostrich alternating rungs cleanly!
                spriteName = "hires_hen_climb"
                let climbAlt = ((ch.y / 4) & 1) != 0
                flipX = climbAlt
                drawW = 36; drawH = 68
                bob = climbAlt ? 1.8 : 0.0
                rot = climbAlt ? 0.035 : -0.035
            case 6, 7:
                spriteName = "hires_hen_eat"
                flipX = false
                drawW = 65; drawH = 58
                rot = sinf(t * 14.0 + Float(ch.id)) * 0.045
                bob = abs(sinf(t * 14.0 + Float(ch.id))) * 1.6
            case 8, 9:
                spriteName = "hires_hen_eat"
                flipX = true
                drawW = 65; drawH = 58
                rot = -sinf(t * 14.0 + Float(ch.id)) * 0.045
                bob = abs(sinf(t * 14.0 + Float(ch.id))) * 1.6
            default:
                let phase = abs(ch.x) % 8
                let walkB = (phase >= 4)
                spriteName = walkB ? "hires_hen_walk1" : "hires_hen_walk0"
                flipX = false
                drawW = walkB ? 61 : 46; drawH = 68
                switch phase {
                case 0, 1: drawH *= 0.97; bob = 0
                case 2, 3: drawW *= 0.97; drawH *= 1.03; bob = 2.6; rot = -0.045
                case 4, 5: bob = 1.6; rot = -0.055
                default:   drawH *= 0.98; bob = 0.4; rot = -0.02
                }
            }
            if idx != 4 && idx != 5 {
                b.sprite("dot", x: r.cx, y: feetY + 1, w: 38, h: 10, color: color(0, 0, 0, 0.36))
            }
            b.sprite(spriteName, x: r.cx, y: feetY + drawH * 0.5 + bob - 2, w: drawW, h: drawH, rotation: rot, flipX: flipX)
        }

        // 8. Pixar Hen-House Harry (feet planted squarely, alternating climb, fluid 4-phase stride & idle breathing!)
        let hideHarry = (game.phase == .harryDying) && (game.tickCount % 4 < 2)
        if !hideHarry {
            let feetY = Self.boardOriginY + Float(game.harryY - 16) * Self.boardScaleY
            let cx = Self.boardOriginX + Float(game.harryX + 4) * Self.boardScaleX
            let hName: String
            var flipX = (game.harryFacing < 0)
            var drawW: Float
            var drawH: Float
            var bob: Float = 0
            var rot: Float = 0
            if game.harryState == .onLadder {
                // Alternate left/right hand & knee rungs every 4 BBC pixels climbed!
                hName = "hires_harry_climb"
                let climbAlt = ((game.harryY / 4) & 1) != 0
                flipX = climbAlt
                drawW = 30; drawH = 62
                bob = climbAlt ? 1.8 : 0.0
                rot = climbAlt ? 0.04 : -0.04
            } else if game.harryState == .inJump || game.harryState == .falling {
                hName = "hires_harry_walk1"
                let rising = game.harryState == .inJump && game.harryFallScaledVY < 10
                drawW = rising ? 40 : 44
                drawH = rising ? 61 : 56
                rot = flipX ? (rising ? 0.07 : -0.05) : (rising ? -0.07 : 0.05)
            } else {
                let phase = abs(game.harryX) % 8
                let walkB = (phase >= 4)
                let moving = (game.harrySpriteName != "harry_walk_right_0" && game.harrySpriteName != "harry_walk_left_0") || phase != 0
                let facingSign: Float = flipX ? 1.0 : -1.0
                hName = walkB ? "hires_harry_walk1" : "hires_harry_walk0"
                drawW = walkB ? 40 : 33
                drawH = 56
                if moving {
                    switch phase {
                    case 0, 1: drawH *= 0.97; bob = 0
                    case 2, 3: drawW *= 0.96; drawH *= 1.03; bob = 2.6; rot = facingSign * 0.045
                    case 4, 5: bob = 1.4; rot = facingSign * 0.055
                    default:   drawH *= 0.98; bob = 0.3; rot = facingSign * 0.02
                    }
                } else {
                    let breath = sinf(t * 2.8)
                    drawH *= (1.0 + breath * 0.015)
                    drawW *= (1.0 - breath * 0.010)
                }
            }
            // Soft grounded contact shadow
            if game.harryState == .onWall || game.harryState == .onLift {
                b.sprite("dot", x: cx, y: feetY + 1, w: 34, h: 9, color: color(0, 0, 0, 0.42))
            }
            // Subtle warm hero rim halo so Harry pops brilliantly
            additive.sprite("dot", x: cx, y: feetY + drawH * 0.5, w: 72, h: 78, color: glow(color(1.0, 0.86, 0.44, 1), 0.16))
            b.sprite(hName, x: cx, y: feetY + drawH * 0.5 + bob - 1, w: drawW, h: drawH, rotation: rot, flipX: flipX)
        }

        // 9. Ambient dust motes, pickup starbursts, feather bursts & floating score popups
        fx.draw(time: animTime, into: &b, additive: &additive, hud: &hud)
    }

    // MARK: Authentic BBC Micro MODE 2 Playfield (F12 off)

    private func drawBBCWorld(into b: inout SpriteBatch) {
        let leftEdge = Self.boardOriginX - 4
        let rightEdge = Self.boardOriginX + Float(160) * Self.boardScaleX + 4
        b.rect(x: leftEdge, y: Self.bottomBandH, w: 2, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.18, 0.05, 0.22, 1))
        b.rect(x: rightEdge - 2, y: Self.bottomBandH, w: 2, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.18, 0.05, 0.22, 1))

        for y in 0..<25 {
            for x in 0..<20 {
                if (game.readBoard(x: x, y: y) & 1) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_wall", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                }
            }
        }
        for y in 0..<25 {
            for x in 0..<20 {
                if (game.readBoard(x: x, y: y) & 2) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_ladder", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                }
            }
        }
        if game.hasLift {
            let r1 = Self.bbcRect(x: game.liftX, yTop: game.liftY1, w: 16, h: 4)
            let r2 = Self.bbcRect(x: game.liftX, yTop: game.liftY2, w: 16, h: 4)
            b.sprite("tile_lift", x: r1.cx, y: r1.cy, w: r1.pw, h: r1.ph)
            b.sprite("tile_lift", x: r2.cx, y: r2.cy, w: r2.pw, h: r2.ph)
        }
        for y in 0..<25 {
            for x in 0..<20 {
                let cell = game.readBoard(x: x, y: y)
                if (cell & 4) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_egg", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                } else if (cell & 8) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_grain", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                }
            }
        }
        let cageName = game.duck.loose ? "cage_empty" : "cage_with_duck"
        let cr = Self.bbcRect(x: ChuckieData.cageSpriteX, yTop: ChuckieData.cageSpriteY, w: 24, h: 48)
        b.sprite(cageName, x: cr.cx, y: cr.cy, w: cr.pw, h: cr.ph)

        let duckSprites = ["duck_fly_right_down", "duck_fly_right_up", "duck_fly_left_down", "duck_fly_left_up"]
        let dName = duckSprites[game.duck.directionFlap & 3]
        let dr = Self.bbcRect(x: game.duck.x, yTop: game.duck.y, w: 16, h: 24)
        b.sprite(dName, x: dr.cx, y: dr.cy, w: dr.pw, h: dr.ph)

        let chkSprites = [
            "chicken_right_0", "chicken_right_1",
            "chicken_left_0", "chicken_left_1",
            "chicken_climb_0", "chicken_climb_1",
            "chicken_eat_right_0", "chicken_eat_right_1",
            "chicken_eat_left_0", "chicken_eat_left_1",
        ]
        for ch in game.chickens {
            let idx = max(0, min(chkSprites.count - 1, ch.spriteIndex))
            let name = chkSprites[idx]
            let sp = ChuckieSpritesData.all[name]!
            let drawX = (idx >= 8) ? (ch.x - 8) : ch.x
            let r = Self.bbcRect(x: drawX, yTop: ch.y, w: sp.width, h: sp.height)
            b.sprite(name, x: r.cx, y: r.cy, w: r.pw, h: r.ph)
        }

        let hideHarry = (game.phase == .harryDying) && (game.tickCount % 4 < 2)
        if !hideHarry {
            let hName = game.harrySpriteName
            let sp = ChuckieSpritesData.all[hName] ?? ChuckieSpritesData.all["harry_walk_right_0"]!
            let hr = Self.bbcRect(x: game.harryX, yTop: game.harryY, w: sp.width, h: sp.height)
            b.sprite(hName, x: hr.cx, y: hr.cy, w: hr.pw, h: hr.ph)
        }
    }

    // MARK: Shared BBC Frame HUD

    private func drawScoreLine(hiRes: Bool, into b: inout SpriteBatch) {
        let bandCol = hiRes ? color(0.05, 0.025, 0.012, 0.94) : Self.bbcBlack
        b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: Self.topBandH, color: bandCol)
        if hiRes {
            b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: 2, color: color(0.95, 0.72, 0.24, 0.55))
        }
        let snap = game.snapshot
        let baseY = Self.picH - 29
        b.text(String(format: "SCORE %06d", snap.score), x: 24, y: baseY, size: 22, style: .micro, align: .left, color: Self.bbcYellow)
        b.text(String(format: "HIGH %06d", snap.highScore), x: Self.picW * 0.5, y: baseY, size: 22, style: .micro, align: .center, color: hiRes ? color(1.0, 0.90, 0.65) : Self.bbcMagenta)
        let rightTxt = snap.duckLoose ? "LVL \(snap.levelNumber)!" : "LEVEL \(snap.levelNumber)"
        b.text(rightTxt, x: Self.picW - 24, y: baseY, size: 22, style: .micro, align: .right, color: snap.duckLoose ? color(1.0, 0.42, 0.26) : Self.bbcCyan)
    }

    private func drawBottomHUD(hiRes: Bool, into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.bottomBandH, color: hiRes ? color(0.05, 0.025, 0.012, 0.94) : Self.bbcBlack)
        let snap = game.snapshot
        let spares = max(0, min(8, snap.lives - 1))
        for i in 0..<spares {
            if hiRes {
                sprites.sprite("hires_egg", x: 30 + Float(i) * 22, y: 12, w: 14, h: 17)
            } else {
                sprites.sprite("hud_life", x: 32 + Float(i) * 28, y: 12, w: 20, h: 10)
            }
        }
        if spares == 0 {
            b.text("LAST LIFE", x: 24, y: 6, size: 12, style: .micro, align: .left, color: Self.bbcRed)
        }
        b.text("P\(snap.activePlayer + 1)/\(snap.totalPlayers)  EGGS \(12 - snap.eggsRemaining)/12", x: 430, y: 6, size: 13, style: .micro, align: .center, color: hiRes ? color(0.68, 0.96, 0.44) : Self.bbcGreen)
        let bonusCol = snap.clockStopped ? Self.bbcCyan : Self.bbcYellow
        b.text(String(format: "BONUS %04d", snap.bonus), x: 740, y: 6, size: 13, style: .micro, align: .center, color: bonusCol)
        b.text(String(format: "TIME %03d", snap.timer), x: 996, y: 6, size: 13, style: .micro, align: .right, color: snap.clockStopped ? Self.bbcCyan : (hiRes ? color(1.0, 0.85, 0.56) : Self.bbcMagenta))
    }

    private func drawCard(x: Float, y: Float, w: Float, h: Float, hiRes: Bool, into b: inout SpriteBatch) {
        if hiRes {
            b.rect(x: x - 3, y: y - 3, w: w + 6, h: h + 6, color: color(0.95, 0.72, 0.24, 0.88))
            b.rect(x: x, y: y, w: w, h: h, color: color(0.11, 0.06, 0.03, 0.94))
            b.rect(x: x + 2, y: y + 2, w: w - 4, h: h - 4, color: color(0.06, 0.03, 0.015, 0.96))
        } else {
            b.rect(x: x - 6, y: y - 6, w: w + 12, h: h + 12, color: Self.bbcBlack)
            b.rect(x: x, y: y, w: w, h: h, color: color(0.06, 0.02, 0.12, 0.96))
        }
    }

    // MARK: Title Screens & Pages

    private func drawHiResTitleOverlay(into world: inout SpriteBatch, additive: inout SpriteBatch, hud: inout SpriteBatch) {
        fx.draw(time: animTime, into: &world, additive: &additive, hud: &hud)

        // Bold embossed golden title banner cleanly at top
        hud.rect(x: 112, y: 616, w: 800, h: 90, color: color(0.06, 0.03, 0.015, 0.95))
        hud.rect(x: 112, y: 706, w: 800, h: 3, color: color(1.0, 0.82, 0.30, 0.96))
        hud.rect(x: 112, y: 613, w: 800, h: 3, color: color(1.0, 0.82, 0.30, 0.96))
        hud.text("CHUCKIE EGG", x: Self.picW * 0.5 + 3, y: 636, size: 62, style: .display, align: .center, color: color(0.08, 0.03, 0.01, 0.95))
        hud.glowText("CHUCKIE EGG", x: Self.picW * 0.5, y: 640, size: 62, style: .display, align: .center, color: color(1.0, 0.88, 0.28, 1), glowStrength: 0.72)

        // Crisp dark pill subtitle right beneath title banner
        hud.rect(x: 242, y: 582, w: 540, h: 26, color: color(0.06, 0.03, 0.015, 0.94))
        hud.text("2027 HI-RES EDITION  ·  BBC MICRO (1983) VIA F12", x: Self.picW * 0.5, y: 589, size: 13, style: .micro, align: .center, color: color(0.68, 0.94, 1.0))

        // Unobstructed golden-framed hero diorama showcase
        if renderer.atlas.has("hires_title_art") {
            hud.rect(x: 334, y: 222, w: 356, h: 356, color: color(0.96, 0.76, 0.26, 0.95))
            hud.sprite("hires_title_art", x: Self.picW * 0.5, y: 400, w: 344, h: 344)
        }

        // Blinking Play prompt cleanly beneath hero art
        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = (controlMode == .joystick) ? "PRESS SPACE, F1 OR ✕ / A TO PLAY" : "PRESS SPACE OR F1 TO PLAY"
            hud.rect(x: 256, y: 178, w: 512, h: 34, color: color(0.05, 0.025, 0.01, 0.94))
            hud.text(prompt, x: Self.picW * 0.5, y: 188, size: 18, style: .micro, align: .center, color: Self.bbcYellow)
        }

        // Deep velvety Top 3 High Scores card
        drawCard(x: 248, y: 52, w: 528, h: 114, hiRes: true, into: &hud)
        hud.text("HIGH SCORES - TOP 3", x: Self.picW * 0.5, y: 142, size: 14, style: .micro, align: .center, color: color(1.0, 0.78, 0.30))
        for i in 0..<min(3, game.highScores.entries.count) {
            let e = game.highScores.entries[i]
            let rowY = Float(114 - i * 25)
            hud.text(String(format: "%d.   %06d    %@", i + 1, e.score, e.name), x: 368, y: rowY, size: 17, style: .micro, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
        }

        hud.rect(x: 132, y: 14, w: 760, h: 24, color: color(0.05, 0.025, 0.01, 0.88))
        hud.text("F4 MUSIC · F5 SCORES · F6 CONTROLS · F7 BRIEFING · F8 \(controlMode.title) · F9 \(playerCount)P · F12 BBC", x: Self.picW * 0.5, y: 21, size: 12, style: .micro, align: .center, color: color(0.95, 0.90, 0.78))
    }

    private func drawBBCTitleOverlay(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 92, y: 692, w: 840, h: 4, color: Self.bbcYellow)
        b.rect(x: 92, y: 500, w: 840, h: 4, color: Self.bbcMagenta)

        let letters: [(String, Float)] = [
            ("banner_C", 148), ("banner_H", 224), ("banner_U", 300), ("banner_C", 376),
            ("banner_K", 452), ("banner_I", 528), ("banner_E", 604),
            ("banner_E", 716), ("banner_G", 792), ("banner_G", 868),
        ]
        for (name, cx) in letters {
            sprites.sprite(name, x: cx, y: 604, w: 68, h: 96)
        }
        b.text("BBC MICRO (A&F SOFTWARE, 1983) · v0.2", x: Self.picW * 0.5, y: 516, size: 16, style: .micro, align: .center, color: Self.bbcCyan)

        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = (controlMode == .joystick) ? "PRESS SPACE, F1 OR ✕ / A TO PLAY" : "PRESS SPACE OR F1 TO PLAY"
            b.text(prompt, x: Self.picW * 0.5, y: 432, size: 20, style: .micro, align: .center, color: Self.bbcYellow)
        }

        let hFrame = (Int(animTime * 6) % 3)
        sprites.sprite("harry_walk_right_\(hFrame)", x: 142, y: 256, w: 64, h: 76)
        sprites.sprite("tile_egg", x: 196, y: 230, w: 34, h: 20)
        sprites.sprite("tile_wall", x: 96, y: 204, w: 64, h: 24)
        sprites.sprite("tile_wall", x: 160, y: 204, w: 64, h: 24)

        let cFrame = (Int(animTime * 5) % 2)
        sprites.sprite("chicken_left_\(cFrame)", x: 882, y: 266, w: 60, h: 92)
        sprites.sprite("tile_egg", x: 828, y: 230, w: 34, h: 20)
        sprites.sprite("tile_wall", x: 808, y: 204, w: 64, h: 24)
        sprites.sprite("tile_wall", x: 872, y: 204, w: 64, h: 24)

        b.rect(x: 264, y: 352, w: 496, h: 2, color: Self.bbcGreen)
        b.text("HIGH SCORES - TOP 3", x: Self.picW * 0.5, y: 320, size: 17, style: .micro, align: .center, color: Self.bbcMagenta)
        for i in 0..<min(3, game.highScores.entries.count) {
            let e = game.highScores.entries[i]
            let rowY = Float(276 - i * 40)
            b.text(String(format: "%d.   %06d    %@", i + 1, e.score, e.name), x: 340, y: rowY, size: 20, style: .micro, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
        }

        b.text("F5 SCORES · F6 CONTROLS · F7 BRIEFING · F8 \(controlMode.title) · F9 \(playerCount)P · F12 HI-RES", x: Self.picW * 0.5, y: 89, size: 13, style: .micro, align: .center, color: Self.bbcWhite)
    }

    private func drawPage(_ page: Page, hiRes: Bool, into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 40, y: 24, w: Self.picW - 80, h: Self.picH - Self.topBandH - 36, color: hiRes ? color(0.95, 0.72, 0.24, 0.90) : Self.bbcBlack)
        b.rect(x: 44, y: 28, w: Self.picW - 88, h: Self.picH - Self.topBandH - 44, color: hiRes ? color(0.05, 0.025, 0.012, 0.97) : color(0.03, 0.02, 0.08, 1))

        switch page {
        case .scores:
            b.text("CHUCKIE EGG", x: Self.picW * 0.5, y: 636, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("HIGH SCORE TABLE", x: Self.picW * 0.5, y: 598, size: 20, style: .micro, align: .center, color: hiRes ? color(0.72, 0.94, 1.0) : Self.bbcMagenta)
            for (i, e) in game.highScores.entries.enumerated() {
                let y = Float(544 - i * 40)
                let col: RGBA = (i == 0) ? Self.bbcYellow : (i < 3 ? Self.bbcWhite : Self.bbcCyan)
                b.text(String(format: "%2d.   %06d    %@", i + 1, e.score, e.name), x: 300, y: y, size: 21, style: .micro, align: .left, color: col)
            }
        case .controls:
            b.text("CONTROLS", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            let rows: [(String, String)] = [
                ("START", "SPACE, RETURN, F1 OR ✕ / A"),
                ("RUN / CLIMB", "ARROWS, W A S D OR STICK / D-PAD"),
                ("JUMP", "SPACE, Z, J, SHIFT, CTRL OR ✕ / A"),
                ("PAUSE / RESUME", "F2, ESC, P OR OPTIONS / ✕ / ○"),
                ("PLAYERS", "F9: 1P, 2P, 3P OR 4P (TITLE)"),
                ("CONTROL MODE", "F8: KEYS OR JOYSTICK + RUMBLE"),
                ("SOUND / MUSIC", "F3 OR M (SFX)  ·  F4 (MUSIC)"),
                ("HI-RES / BBC", "F12 OR G (LIVE TOGGLE)"),
                ("FULLSCRN / END GAME", "F10 (CTRL+CMD+F) · F11 (END / TITLE)"),
            ]
            for (i, row) in rows.enumerated() {
                let y = Float(560 - i * 44)
                b.text(row.0, x: 120, y: y, size: 17, style: .micro, align: .left, color: hiRes ? color(0.68, 0.96, 0.44) : Self.bbcGreen)
                b.text(row.1, x: 420, y: y, size: 17, style: .micro, align: .left, color: Self.bbcWhite)
            }
            b.text("F8: \(f8ControlStatus(showNoController: true))  ·  F9: \(playerCount) PLAYER\(playerCount > 1 ? "S" : "")", x: Self.picW * 0.5, y: 122, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .briefing:
            b.text("MISSION BRIEFING", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("COLLECT ALL 12 EGGS BEFORE TIME RUNS OUT!", x: Self.picW * 0.5, y: 586, size: 17, style: .micro, align: .center, color: hiRes ? color(1.0, 0.78, 0.34) : Self.bbcMagenta)
            let items: [(String, Float, Float, String, String)] = hiRes ? [
                ("hires_egg", 28, 36, "EGG (+100 EVERY 4 LEVELS)", "100-1,000"),
                ("hires_grain", 29, 40, "GRAIN (PAUSES CLOCK BRIEFLY)", "50 PTS"),
                ("__lift__", 48, 14, "ALTERNATING LIFTS (LVL 3-7)", "RIDE UP"),
                ("hires_hen_walk0", 31, 46, "HENS / OSTRICHES (EAT GRAIN)", "AVOID!"),
                ("hires_duck_up", 43, 40, "MOTHER DUCK (FREE FROM LVL 9)", "CHASE!"),
                ("hires_harry_walk0", 26, 44, "5 LIVES · EXTRA LIFE / 10,000", "HARRY"),
            ] : [
                ("tile_egg", 32, 20, "EGG (+100 EVERY 4 LEVELS)", "100-1,000"),
                ("tile_grain", 32, 20, "GRAIN (PAUSES CLOCK BRIEFLY)", "50 PTS"),
                ("tile_lift", 44, 12, "ALTERNATING LIFTS (LVL 3-7)", "RIDE UP"),
                ("chicken_right_0", 26, 38, "HENS / OSTRICHES (EAT GRAIN)", "AVOID!"),
                ("duck_fly_right_up", 38, 34, "MOTHER DUCK (FREE FROM LVL 9)", "CHASE!"),
                ("harry_walk_right_0", 26, 34, "5 LIVES · EXTRA LIFE / 10,000", "HARRY"),
            ]
            for (i, item) in items.enumerated() {
                let y = Float(520 - i * 54)
                if item.0 == "__lift__" {
                    b.rect(x: 164, y: y - 10, w: 2, h: 36, color: color(0.55, 0.60, 0.68))
                    b.rect(x: 202, y: y - 10, w: 2, h: 36, color: color(0.55, 0.60, 0.68))
                    b.rect(x: 158, y: y + 2, w: 52, h: 11, color: color(0.32, 0.18, 0.08))
                    b.rect(x: 160, y: y + 6, w: 48, h: 6, color: color(0.84, 0.62, 0.22))
                    b.rect(x: 159, y: y + 11, w: 50, h: 2.5, color: color(1.0, 0.88, 0.42))
                } else {
                    sprites.sprite(item.0, x: 184, y: y + 8, w: item.1, h: item.2)
                }
                b.text(item.3, x: 238, y: y, size: 16, style: .micro, align: .left, color: Self.bbcWhite)
                b.text(item.4, x: 868, y: y, size: 16, style: .micro, align: .right, color: Self.bbcYellow)
            }
            b.text("L1-8: HENS · L9-16: MOTHER DUCK FREE · L17+: BOTH · L33+: FAST HENS", x: Self.picW * 0.5, y: 136, size: 12, style: .micro, align: .center, color: Self.bbcCyan)
        }
        b.text("PRESS ESC, ○/B OR SAME F-KEY TO CLOSE", x: Self.picW * 0.5, y: 66, size: 14, style: .micro, align: .center, color: color(0.65, 0.75, 0.9, 1))
    }

    private func drawHighScoreEntry(hiRes: Bool, into b: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.picH - Self.topBandH, color: hiRes ? color(0.05, 0.025, 0.015, 1) : Self.bbcBlack)
        b.text("CHUCKIE EGG", x: Self.picW * 0.5, y: 560, size: 36, style: .title, align: .center, color: Self.bbcYellow)
        b.text("NEW HIGH SCORE!", x: Self.picW * 0.5, y: 492, size: 26, style: .micro, align: .center, color: Self.bbcCyan)
        b.text("PLAYER \(game.activePlayer + 1)  ·  SCORE: \(String(format: "%06d", game.currentPlayer.score))", x: Self.picW * 0.5, y: 428, size: 22, style: .micro, align: .center, color: Self.bbcYellow)
        b.text("TYPE YOUR NAME, THEN PRESS RETURN:", x: Self.picW * 0.5, y: 348, size: 18, style: .micro, align: .center, color: Self.bbcWhite)
        b.rect(x: 280, y: 260, w: 464, h: 52, color: color(0.10, 0.04, 0.16, 1))
        let cursor = Int(animTime * 3) % 2 == 0 ? "_" : " "
        b.text(nameBuffer + cursor, x: Self.picW * 0.5, y: 276, size: 26, style: .micro, align: .center, color: Self.bbcYellow)
    }

    private func f8ControlStatus(showNoController: Bool) -> String {
        if controlMode == .joystick, let bat = input.controllerBattery {
            return bat.isCharging ? "JOYSTICK (CHARGING \(bat.percent)%)" : "JOYSTICK (\(bat.percent)%)"
        }
        if showNoController && !input.hasController {
            return "\(controlMode.title) (NO CONTROLLER)"
        }
        return controlMode.title
    }

    private func drawPausedOverlay(hiRes: Bool, into b: inout SpriteBatch) {
        let statusLine = "F8: \(f8ControlStatus(showNoController: false))  ·  F12: \(displayMode.title)  ·  P\(game.activePlayer + 1)/\(game.totalPlayers)"
        let endGameCol = hiRes ? color(1.0, 0.78, 0.30) : Self.bbcYellow
        switch controllerBanner {
        case .disconnected:
            drawCard(x: 152, y: 226, w: 720, h: 286, hiRes: hiRes, into: &b)
            b.text("PAUSED", x: Self.picW * 0.5, y: 436, size: 38, style: .title, align: .center, color: Self.bbcYellow)
            b.text("CONTROLLER DISCONNECTED", x: Self.picW * 0.5, y: 386, size: 18, style: .micro, align: .center, color: color(1.0, 0.38, 0.24))
            b.text("RECONNECT CONTROLLER OR PRESS SPACE / F1 FOR KEYS", x: Self.picW * 0.5, y: 346, size: 13, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 308, size: 14, style: .micro, align: .center, color: endGameCol)
            b.text(statusLine, x: Self.picW * 0.5, y: 262, size: 14, style: .micro, align: .center, color: Self.bbcCyan)
        case .reconnected:
            drawCard(x: 162, y: 226, w: 700, h: 286, hiRes: hiRes, into: &b)
            b.text("PAUSED", x: Self.picW * 0.5, y: 436, size: 38, style: .title, align: .center, color: Self.bbcYellow)
            b.text("CONTROLLER RECONNECTED", x: Self.picW * 0.5, y: 386, size: 18, style: .micro, align: .center, color: color(0.45, 0.96, 0.44))
            b.text("PRESS F1, F2, SPACE OR ✕ / A / OPTIONS TO RESUME", x: Self.picW * 0.5, y: 346, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 308, size: 14, style: .micro, align: .center, color: endGameCol)
            b.text(statusLine, x: Self.picW * 0.5, y: 262, size: 14, style: .micro, align: .center, color: Self.bbcCyan)
        case .none:
            drawCard(x: 172, y: 238, w: 680, h: 262, hiRes: hiRes, into: &b)
            b.text("PAUSED", x: Self.picW * 0.5, y: 418, size: 40, style: .title, align: .center, color: Self.bbcYellow)
            b.text("F1, F2, ESC OR ✕ / A / OPTIONS TO RESUME", x: Self.picW * 0.5, y: 358, size: 15, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 320, size: 15, style: .micro, align: .center, color: endGameCol)
            b.text(statusLine, x: Self.picW * 0.5, y: 274, size: 15, style: .micro, align: .center, color: Self.bbcCyan)
        }
    }

    private func drawLowBatteryPopup(hiRes: Bool, into b: inout SpriteBatch) {
        let pulse: Float = 0.72 + 0.28 * sinf(Float(animTime) * 8.0)
        let x: Float = 222, y: Float = 656, w: Float = 580, h: Float = 56
        b.rect(x: x - 3, y: y - 3, w: w + 6, h: h + 6, color: color(1.0, 0.36, 0.16, pulse))
        b.rect(x: x, y: y, w: w, h: h, color: color(0.08, 0.02, 0.01, 0.94))
        b.text("LOW CONTROLLER BATTERY: \(lowBatteryToastPercent)%", x: Self.picW * 0.5, y: 686, size: 16, style: .micro, align: .center, color: color(1.0, 0.42, 0.22))
        b.text("PLUG IN SOON - GAME AUTO-PAUSES IF IT DIES", x: Self.picW * 0.5, y: 666, size: 11, style: .micro, align: .center, color: Self.bbcWhite)
    }
}
