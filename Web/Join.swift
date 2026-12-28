import AppleShims
import BBCFrame
import ChuckieEggCore

/// What the page and the tests ask of this game (see BBCGameKit/Web/Sources/Game/WebMain.swift).
extension WebGame {
    /// True while a name is being typed, when the number keys are part of it and not function keys.
    var isTyping: Bool { scene.game.phase == .highScoreEntry }

    /// This game's name for it.
    func toggleFullScreen() { toggleFullscreen() }
    /// The Mac's menu bar, which a web page has none of.
    func updateDisplayModeMenu() {}

    func testState(_ which: Int32) -> Double {
        let g = scene.game
        switch which {
        case 0: return Double(g.currentPlayer.score)
        case 1: return Double(g.currentPlayer.lives)
        case 2: return Double(g.levelIndex + 1)
        case 3: return Double(g.eggsRemaining)
        case 4:
            switch g.phase {
            case .title: return 0
            case .highScoreEntry: return 2
            case .gameOver: return 3
            default: return 1
            }
        case 6: return g.phase == .paused ? 1 : 0
        case 8: return Double(g.harryY)
        default: return Double(g.harryX)
        }
    }

    /// 0 adds points, 1 takes the floor away on the last life, 2 starts a new game past its GET READY card, 3 finishes the level,
    /// 4 plays on, finishing each level at once, to the one given, 5 takes the floor away.
    func testSet(_ which: Int32, _ value: Int) {
        let g = scene.game
        switch which {
        case 0: g.addScore(value)
        case 1: g.playToLastLife(); g.dropFloor()
        case 2:
            g.startNewGame(playerCount: 1)
            g.playUntil { $0.phase == .playing }
        case 3: g.eatAllEggs()
        case 4: g.playToLevel(value)
        default: g.dropFloor()
        }
    }
}

/// Helps for the tests. The rules keep the game's state to themselves, so these only play it, very fast.
extension ChuckieEggGame {
    func playUntil(_ done: (ChuckieEggGame) -> Bool) {
        for _ in 0..<20_000 where !done(self) { stepTick(input: InputState()) }
        _ = consumeAudioEvents()
        _ = consumePickupEvents()
    }
    func dropFloor() {
        for y in 0..<25 { for x in 0..<20 { writeBoard(x: x, y: y, value: 0) } }
    }
    func playToLastLife() {
        while currentPlayer.lives > 1 {
            let lives = currentPlayer.lives
            playUntil { $0.phase == .playing }
            dropFloor()
            playUntil { $0.currentPlayer.lives < lives }
        }
        playUntil { $0.phase == .playing }
    }
    /// Puts each egg not yet taken where Harry is.
    func eatAllEggs() {
        playUntil { $0.phase == .playing }
        for i in 0..<12 where !currentPlayer.eggCollected[i] && phase == .playing {
            writeBoard(x: harryBoardX, y: harryBoardY, value: UInt8(i << 4 | 4))
            stepTick(input: InputState())
        }
    }
    func playToLevel(_ level: Int) {
        for _ in 0..<200 where levelIndex + 1 < level {
            let now = levelIndex
            eatAllEggs()
            playUntil { $0.levelIndex != now || $0.phase == .playing || $0.phase == .gameOver || $0.phase == .highScoreEntry }
        }
    }
}

// This game's names for what the shared code calls something else.

typealias TerrainUniforms = BackdropUniforms
typealias Glyph = GlyphEntry

extension AtlasRect {
    init(uv: SIMD4<Float>, pixelSize: CGSize) { self.init(px: CGRect(origin: .zero, size: pixelSize), uv: uv) }
    var pixelSize: CGSize { px.size }
}
extension GlyphEntry {
    init(rect: AtlasRect, advance: CGFloat, cell: CGSize, descentPad: CGFloat, pad: CGFloat) {
        self.init(rect: rect, cell: cell, advance: advance, pad: pad, descentPad: descentPad)
    }
}
extension FontStyle {
    /// As Export.swift numbers them.
    init?(rawValue: Int) { self = Self.allCases[rawValue] }
}

extension CompositeUniforms {
    /// Which picture, and whether it glows.
    var a: SIMD4<Float> { game.scene.displayMode == .modern ? SIMD4(0, shake.z, 0, 1) : SIMD4(2, 0, 0, 1) }
}
extension FrameData {
    var terrain: BackdropUniforms? { backdrop }
    var twist: SIMD4<Float> { composite.shake }
}

extension GameScene {
    /// init does this already.
    func restoreDisplayMode() {}

    /// Also builds the frame. The Mac's window lets no more than a 20th of a second go by at once.
    func update(dt: Double, viewPoints: CGSize, pixelHeight: CGFloat) { update(dt: min(0.05, dt), into: ChuckieEggWeb.game.frame) }

    /// Turns what this game's own renderer is given into what the shared one is.
    func buildFrame(_ f: FrameData) {
        // Light is added to what is behind it: with no alpha, that is what the shared renderer does.
        f.world += f.worldAdditive.map { var s = $0; s.color.w = 0; return s }
        f.worldAdditive.removeAll(keepingCapacity: true)
        // Its positions run from a corner of the picture, and the shared ones from the middle.
        let w = Float(max(1, hostViewSize.width)), h = Float(max(1, hostViewSize.height))
        f.worldXform = SIMD4(Self.picW / 2, Self.picH / 2, 2 / Self.picW, 2 / Self.picH)
        f.hudXform = f.worldXform
        f.overlayXform = SIMD4(w / 2, h / 2, 2 / w, 2 / h)
    }
}

extension AudioEngine {
    /// init does this already.
    func start() {}
}

extension InputManager {
    /// The mouse never plays this game.
    func mouseMoved(to p: CGPoint, delta: Double) {}
    func mouseButton(_ which: Int, down: Bool) {}
}
