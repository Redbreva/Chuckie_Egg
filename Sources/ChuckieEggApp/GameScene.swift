import AppKit
import ChuckieEggCore
import simd

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
}

final class GameScene {
    enum Page { case scores, controls, briefing }

    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let game: ChuckieEggGame
    weak var host: GameSceneHost?

    var controlMode: ControlMode {
        didSet {
            UserDefaults.standard.set(controlMode.rawValue, forKey: "controlMode")
            input.setDevices(controller: controlMode == .joystick)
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
        var initialCtrl = savedCtrl.flatMap(ControlMode.init(rawValue:)) ?? .keys
        if initialCtrl == .joystick && !input.hasController {
            initialCtrl = .keys
        }
        self.controlMode = initialCtrl
        input.setDevices(controller: initialCtrl == .joystick)

        let savedPlayers = UserDefaults.standard.integer(forKey: "playerCount")
        self.playerCount = (1...4).contains(savedPlayers) ? savedPlayers : 1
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

    // MARK: BBC Function-Key Strip

    func stripKeys() -> [StripKey] {
        let isTitle = (game.phase == .title)
        let isPaused = (game.phase == .paused)
        let isPlaying = (game.phase == .playing || game.phase == .getReady || game.phase == .bonusCount || game.phase == .harryDying)

        let f1Label = isPaused ? "RESUME" : (isPlaying ? "PLAYING" : "PLAY")
        let f1State: StripKey.State = isPlaying ? .on : ((isTitle || isPaused) ? .normal : .dim)
        let f2State: StripKey.State = isPaused ? .on : (game.phase == .playing ? .normal : .dim)
        let f3State: StripKey.State = audio.soundEnabled ? .on : .normal
        let f5State: StripKey.State = isTitle ? (activePage == .scores ? .on : .normal) : .dim
        let f6State: StripKey.State = isTitle ? (activePage == .controls ? .on : .normal) : .dim
        let f7State: StripKey.State = isTitle ? (activePage == .briefing ? .on : .normal) : .dim
        let f8Available = (isTitle || isPaused) && input.hasController
        let f8State: StripKey.State = f8Available ? (controlMode == .joystick ? .on : .normal) : .dim
        let f9State: StripKey.State = isTitle ? .normal : .dim
        let f11State: StripKey.State = isTitle ? .dim : .normal

        return [
            StripKey(label: "F1", title: f1Label, state: f1State),
            StripKey(label: "F2", title: "PAUSE", status: isPaused ? "ON" : "", state: f2State),
            StripKey(label: "F3", title: "SOUND", status: audio.soundEnabled ? "ON" : "OFF", state: f3State),
            StripKey(label: "F4", title: "MUSIC", status: "—", state: .dim),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controlMode.title, state: f8State),
            StripKey(label: "F9", title: "PLAYERS", status: "\(playerCount)P", state: f9State),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            StripKey(label: "F11", title: "TITLE", state: f11State),
            StripKey(label: "F12", title: "HI-RES", status: "BBC", state: .dim),
        ]
    }

    func pressKey(_ n: Int) {
        switch n {
        case 1:
            if game.phase == .title {
                activePage = nil
                game.startNewGame(playerCount: playerCount)
                input.clearFramePresses()
                input.syncControllerEdges()
            } else if game.phase == .paused {
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 2:
            if game.phase == .playing || game.phase == .paused {
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 3:
            audio.soundEnabled.toggle()
        case 5:
            if game.phase == .title { activePage = (activePage == .scores) ? nil : .scores }
        case 6:
            if game.phase == .title { activePage = (activePage == .controls) ? nil : .controls }
        case 7:
            if game.phase == .title { activePage = (activePage == .briefing) ? nil : .briefing }
        case 8:
            if (game.phase == .title || game.phase == .paused) && input.hasController {
                controlMode = (controlMode == .keys) ? .joystick : .keys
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
                nameBuffer = ""
                game.abandonToHighScoreOrTitle()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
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
        if controlMode == .joystick && !input.hasController {
            controlMode = .keys
        }
        input.setDevices(controller: controlMode == .joystick)

        for (code, fNum) in KeyStrip.fKeyCodes {
            if input.consumePress(code) { pressKey(fNum) }
        }
        if game.phase != .highScoreEntry && input.consumePress(K.m) {
            audio.soundEnabled.toggle()
        }

        switch game.phase {
        case .title:
            if activePage != nil {
                if input.consumeBack() { activePage = nil }
                _ = input.consumeTyped()
                _ = input.pollGameInput()
            } else if input.consumeStart() {
                activePage = nil
                game.startNewGame(playerCount: playerCount)
                input.clearFramePresses()
                input.syncControllerEdges()
            } else {
                _ = input.consumeTyped()
                _ = input.pollGameInput()
            }
        case .paused:
            if input.consumePause() || input.consumeStart() || input.consumeBack() {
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

        if game.tickCount != lastDisplayTick {
            lastDisplayTick = game.tickCount
            let events = game.consumeAudioEvents()
            if events.contains(.deadTune) {
                input.playDeathRumble()
            } else if events.contains(.egg) {
                input.playPickupKick(intensity: 0.28, sharpness: 0.85)
            } else if events.contains(.grain) {
                input.playPickupKick(intensity: 0.18, sharpness: 0.7)
            } else if events.contains(.extraLife) {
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
        var hudSprites = SpriteBatch(atlas: renderer.atlas)
        var hud = SpriteBatch(atlas: renderer.atlas)

        // Pure BBC black playfield background
        world.rect(x: 0, y: 0, w: Self.picW, h: Self.picH, color: Self.bbcBlack)

        switch game.phase {
        case .title:
            drawScoreLine(into: &hud)
            if let page = activePage {
                drawPage(page, into: &hud, sprites: &hudSprites)
            } else {
                drawTitleOverlay(into: &hud, sprites: &hudSprites)
            }
        case .getReady:
            drawBBCWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.rect(x: 272, y: 310, w: 480, h: 140, color: Self.bbcBlack)
            hud.rect(x: 278, y: 316, w: 468, h: 128, color: color(0.08, 0.02, 0.14, 0.96))
            hud.text("GET READY", x: Self.picW * 0.5, y: 392, size: 32, style: .title, align: .center, color: Self.bbcYellow)
            hud.text("PLAYER \(game.activePlayer + 1)  ·  LEVEL \(game.levelIndex + 1)", x: Self.picW * 0.5, y: 344, size: 20, style: .micro, align: .center, color: Self.bbcMagenta)
        case .paused:
            drawBBCWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            drawPausedOverlay(into: &hud)
        case .highScoreEntry:
            drawHighScoreEntry(into: &hud)
            drawScoreLine(into: &hud)
        case .gameOver:
            drawBBCWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.rect(x: 262, y: 274, w: 500, h: 196, color: Self.bbcBlack)
            hud.rect(x: 268, y: 280, w: 488, h: 184, color: color(0.10, 0.02, 0.08, 0.96))
            hud.text("GAME OVER", x: Self.picW * 0.5, y: 396, size: 36, style: .title, align: .center, color: Self.bbcYellow)
            hud.text(String(format: "SCORE %06d", game.currentPlayer.score), x: Self.picW * 0.5, y: 344, size: 22, style: .micro, align: .center, color: Self.bbcCyan)
            hud.text("PRESS SPACE, F1 OR ✕ / A FOR TITLE", x: Self.picW * 0.5, y: 302, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
        default:
            drawBBCWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
        }

        frame.world = world.items
        frame.hudSprites = hudSprites.items
        frame.hud = hud.items

        var overlay = SpriteBatch(atlas: renderer.atlas)
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    // MARK: Authentic BBC Micro MODE 2 Playfield

    private func drawBBCWorld(into b: inout SpriteBatch) {
        // Subtle playfield frame guides aligned to 160x256 board
        let leftEdge = Self.boardOriginX - 4
        let rightEdge = Self.boardOriginX + Float(160) * Self.boardScaleX + 4
        b.rect(x: leftEdge, y: Self.bottomBandH, w: 2, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.18, 0.05, 0.22, 1))
        b.rect(x: rightEdge - 2, y: Self.bottomBandH, w: 2, h: Self.picH - Self.topBandH - Self.bottomBandH, color: color(0.18, 0.05, 0.22, 1))

        // 1. Walls (green bricks)
        for y in 0..<25 {
            for x in 0..<20 {
                let cell = game.readBoard(x: x, y: y)
                if (cell & 1) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_wall", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                }
            }
        }
        // 2. Ladders (magenta)
        for y in 0..<25 {
            for x in 0..<20 {
                let cell = game.readBoard(x: x, y: y)
                if (cell & 2) != 0 {
                    let r = Self.bbcRect(x: x * 8, yTop: y * 8 + 7, w: 8, h: 8)
                    b.sprite("tile_ladder", x: r.cx, y: r.cy, w: r.pw, h: r.ph)
                }
            }
        }
        // 3. Lifts (yellow alternating platforms)
        if game.hasLift {
            let r1 = Self.bbcRect(x: game.liftX, yTop: game.liftY1, w: 16, h: 4)
            let r2 = Self.bbcRect(x: game.liftX, yTop: game.liftY2, w: 16, h: 4)
            b.sprite("tile_lift", x: r1.cx, y: r1.cy, w: r1.pw, h: r1.ph)
            b.sprite("tile_lift", x: r2.cx, y: r2.cy, w: r2.pw, h: r2.ph)
        }
        // 4. Eggs (yellow) & Grain (magenta)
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
        // 5. Cage (empty if duck loose, cutout if caged)
        let cageName = game.duck.loose ? "cage_empty" : "cage_with_duck"
        let cr = Self.bbcRect(x: ChuckieData.cageSpriteX, yTop: ChuckieData.cageSpriteY, w: 24, h: 48)
        b.sprite(cageName, x: cr.cx, y: cr.cy, w: cr.pw, h: cr.ph)

        // 6. Mother Duck (yellow, flapping)
        let duckSprites = ["duck_fly_right_down", "duck_fly_right_up", "duck_fly_left_down", "duck_fly_left_up"]
        let dName = duckSprites[game.duck.directionFlap & 3]
        let dr = Self.bbcRect(x: game.duck.x, yTop: game.duck.y, w: 16, h: 24)
        b.sprite(dName, x: dr.cx, y: dr.cy, w: dr.pw, h: dr.ph)

        // 7. Hens / Ostriches (cyan)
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

        // 8. Hen-House Harry (yellow, flashing on death)
        let hideHarry = (game.phase == .harryDying) && (game.tickCount % 4 < 2)
        if !hideHarry {
            let hName = game.harrySpriteName
            let sp = ChuckieSpritesData.all[hName] ?? ChuckieSpritesData.all["harry_walk_right_0"]!
            let hr = Self.bbcRect(x: game.harryX, yTop: game.harryY, w: sp.width, h: sp.height)
            b.sprite(hName, x: hr.cx, y: hr.cy, w: hr.pw, h: hr.ph)
        }
    }

    // MARK: Shared BBC Frame HUD

    private func drawScoreLine(into b: inout SpriteBatch) {
        b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: Self.topBandH, color: Self.bbcBlack)
        let snap = game.snapshot
        let baseY = Self.picH - 29
        b.text(String(format: "SCORE %06d", snap.score), x: 24, y: baseY, size: 22, style: .micro, align: .left, color: Self.bbcYellow)
        b.text(String(format: "HIGH %06d", snap.highScore), x: Self.picW * 0.5, y: baseY, size: 22, style: .micro, align: .center, color: Self.bbcMagenta)
        let rightTxt = snap.duckLoose ? "LVL \(snap.levelNumber)!" : "LEVEL \(snap.levelNumber)"
        b.text(rightTxt, x: Self.picW - 24, y: baseY, size: 22, style: .micro, align: .right, color: Self.bbcCyan)
    }

    private func drawBottomHUD(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.bottomBandH, color: Self.bbcBlack)
        let snap = game.snapshot
        let spares = max(0, min(8, snap.lives - 1))
        for i in 0..<spares {
            sprites.sprite("hud_life", x: 32 + Float(i) * 28, y: 12, w: 20, h: 10)
        }
        if spares == 0 {
            b.text("LAST LIFE", x: 24, y: 6, size: 12, style: .micro, align: .left, color: Self.bbcRed)
        }
        b.text("P\(snap.activePlayer + 1)/\(snap.totalPlayers)  EGGS \(12 - snap.eggsRemaining)/12", x: 430, y: 6, size: 13, style: .micro, align: .center, color: Self.bbcGreen)
        let bonusCol = snap.clockStopped ? Self.bbcCyan : Self.bbcYellow
        b.text(String(format: "BONUS %04d", snap.bonus), x: 750, y: 6, size: 13, style: .micro, align: .right, color: bonusCol)
        b.text(String(format: "TIME %03d", snap.timer), x: 996, y: 6, size: 13, style: .micro, align: .right, color: snap.clockStopped ? Self.bbcCyan : Self.bbcMagenta)
    }

    // MARK: Title Screen & Pages

    private func drawTitleOverlay(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        // Pure authentic BBC Micro MODE 2 title screen with giant sprite banner & flanking cast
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
        b.text("BBC MICRO (A&F SOFTWARE, 1983) · v0.1", x: Self.picW * 0.5, y: 516, size: 16, style: .micro, align: .center, color: Self.bbcCyan)

        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = (controlMode == .joystick) ? "PRESS SPACE, F1 OR ✕ / A TO PLAY" : "PRESS SPACE OR F1 TO PLAY"
            b.text(prompt, x: Self.picW * 0.5, y: 432, size: 20, style: .micro, align: .center, color: Self.bbcYellow)
        }

        // Flanking animated MODE 2 cast (yellow Harry & egg left, cyan hen & egg right)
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

        b.text("F5 SCORES · F6 CONTROLS · F7 BRIEFING · F8 \(controlMode.title) · F9 \(playerCount)P", x: Self.picW * 0.5, y: 89, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
    }

    private func drawPage(_ page: Page, into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 40, y: 24, w: Self.picW - 80, h: Self.picH - Self.topBandH - 36, color: Self.bbcBlack)
        b.rect(x: 44, y: 28, w: Self.picW - 88, h: Self.picH - Self.topBandH - 44, color: color(0.03, 0.02, 0.08, 1))

        switch page {
        case .scores:
            b.text("CHUCKIE EGG", x: Self.picW * 0.5, y: 636, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("HIGH SCORE TABLE", x: Self.picW * 0.5, y: 598, size: 20, style: .micro, align: .center, color: Self.bbcMagenta)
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
                ("SOUND", "F3 OR M"),
                ("FULL SCREEN", "F10 OR CTRL+CMD+F"),
                ("TITLE", "F11"),
            ]
            for (i, row) in rows.enumerated() {
                let y = Float(560 - i * 44)
                b.text(row.0, x: 140, y: y, size: 17, style: .micro, align: .left, color: Self.bbcGreen)
                b.text(row.1, x: 420, y: y, size: 17, style: .micro, align: .left, color: Self.bbcWhite)
            }
            b.text("F8: \(controlMode.title)\(input.hasController ? "" : " (NO CONTROLLER)")  ·  F9: \(playerCount) PLAYER\(playerCount > 1 ? "S" : "")", x: Self.picW * 0.5, y: 122, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .briefing:
            b.text("MISSION BRIEFING", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("COLLECT ALL 12 EGGS BEFORE TIME RUNS OUT!", x: Self.picW * 0.5, y: 586, size: 17, style: .micro, align: .center, color: Self.bbcMagenta)
            let items: [(String, Float, Float, String, String)] = [
                ("tile_egg", 32, 20, "EGG (SCALES +100 EVERY 4 LVLS)", "100-1,000"),
                ("tile_grain", 32, 20, "GRAIN (FREEZES CLOCK 20 TICKS)", "50 PTS"),
                ("tile_lift", 44, 12, "ALTERNATING LIFTS (LVL 3-7)", "RIDE UP"),
                ("chicken_right_0", 26, 38, "HENS / OSTRICHES (EAT GRAIN)", "AVOID!"),
                ("duck_fly_right_up", 38, 34, "MOTHER DUCK (FREE FROM LVL 9)", "CHASE!"),
                ("harry_walk_right_0", 26, 34, "5 LIVES · EXTRA LIFE / 10,000", "HARRY"),
            ]
            for (i, item) in items.enumerated() {
                let y = Float(520 - i * 54)
                sprites.sprite(item.0, x: 184, y: y + 8, w: item.1, h: item.2)
                b.text(item.3, x: 238, y: y, size: 16, style: .micro, align: .left, color: Self.bbcWhite)
                b.text(item.4, x: 868, y: y, size: 16, style: .micro, align: .right, color: Self.bbcYellow)
            }
            b.text("ROUND 0: L1-8 CAGED · ROUND 1: L9-16 DUCK ONLY · ROUND 4+: FAST HENS", x: Self.picW * 0.5, y: 136, size: 12, style: .micro, align: .center, color: Self.bbcCyan)
        }
        b.text("PRESS ESC, ○/B OR SAME F-KEY TO CLOSE", x: Self.picW * 0.5, y: 66, size: 14, style: .micro, align: .center, color: color(0.65, 0.75, 0.9, 1))
    }

    private func drawHighScoreEntry(into b: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.picH - Self.topBandH, color: Self.bbcBlack)
        b.text("CHUCKIE EGG", x: Self.picW * 0.5, y: 560, size: 36, style: .title, align: .center, color: Self.bbcYellow)
        b.text("NEW HIGH SCORE!", x: Self.picW * 0.5, y: 492, size: 26, style: .micro, align: .center, color: Self.bbcCyan)
        b.text("PLAYER \(game.activePlayer + 1)  ·  SCORE: \(String(format: "%06d", game.currentPlayer.score))", x: Self.picW * 0.5, y: 428, size: 22, style: .micro, align: .center, color: Self.bbcYellow)
        b.text("TYPE YOUR NAME, THEN PRESS RETURN:", x: Self.picW * 0.5, y: 348, size: 18, style: .micro, align: .center, color: Self.bbcWhite)
        b.rect(x: 280, y: 260, w: 464, h: 52, color: color(0.10, 0.04, 0.16, 1))
        let cursor = Int(animTime * 3) % 2 == 0 ? "_" : " "
        b.text(nameBuffer + cursor, x: Self.picW * 0.5, y: 276, size: 26, style: .micro, align: .center, color: Self.bbcYellow)
    }

    private func drawPausedOverlay(into b: inout SpriteBatch) {
        b.rect(x: 192, y: 250, w: 640, h: 240, color: Self.bbcBlack)
        b.rect(x: 198, y: 256, w: 628, h: 228, color: color(0.06, 0.02, 0.12, 0.96))
        b.text("PAUSED", x: Self.picW * 0.5, y: 404, size: 40, style: .title, align: .center, color: Self.bbcYellow)
        b.text("F1, F2, ESC OR ✕ / A / OPTIONS TO RESUME · F11 TITLE", x: Self.picW * 0.5, y: 344, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
        b.text("F8: \(controlMode.title)  ·  PLAYER \(game.activePlayer + 1)/\(game.totalPlayers)", x: Self.picW * 0.5, y: 300, size: 15, style: .micro, align: .center, color: Self.bbcCyan)
    }
}
