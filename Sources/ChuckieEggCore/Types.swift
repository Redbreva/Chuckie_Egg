import Foundation

public enum GamePhase: Equatable, Sendable {
    case title
    case getReady
    case playing
    case paused
    case bonusCount
    case harryDying
    case gameOver
    case highScoreEntry
}

public enum HarryState: Int, Sendable {
    case onWall = 0
    case onLadder = 1
    case inJump = 2
    case falling = 3
    case onLift = 4
}

public enum ChickenState: Int, Sendable {
    case chooseDir = 0
    case midMove = 1
    case eatGoDown = 2
    case eatConsume = 4
    case eatComeUp = 8
    case eatFinish = 16
}

public struct ChickenDir: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let left  = ChickenDir(rawValue: 1)
    public static let right = ChickenDir(rawValue: 2)
    public static let up    = ChickenDir(rawValue: 4)
    public static let down  = ChickenDir(rawValue: 8)
}

public struct InputState: Sendable {
    public var left: Bool
    public var right: Bool
    public var up: Bool
    public var down: Bool
    public var jump: Bool

    public init(left: Bool = false, right: Bool = false, up: Bool = false, down: Bool = false, jump: Bool = false) {
        self.left = left
        self.right = right
        self.up = up
        self.down = down
        self.jump = jump
    }
}

public struct Chicken: Identifiable, Sendable {
    public let id: Int
    public var x: Int
    public var y: Int
    public var boardX: Int
    public var boardY: Int
    public var state: ChickenState = .chooseDir
    public var dir: ChickenDir = .right
    public var spriteIndex: Int = 0   // 0..9 relative to chicken_right_0 (21)
}

public struct Duck: Sendable {
    public var x: Int = ChuckieData.duckSpawnX
    public var y: Int = ChuckieData.duckSpawnY
    public var vx: Int = 0
    public var vy: Int = 0
    public var directionFlap: Int = 0 // bit 0: wing down/up, bit 1: right(0)/left(2)
    public var loose: Bool = false
}

public struct PlayerProgress: Sendable {
    public var score: Int = 0
    public var lives: Int = ChuckieData.initialLives
    public var levelIndex: Int = 0
    public var bonus: Int = 1000
    public var eggCollected: [Bool] = Array(repeating: false, count: 12)
    public var grainCollected: [Bool] = Array(repeating: false, count: 16)
    public var nextExtraLifeScore: Int = ChuckieData.extraLifeInterval

    public mutating func resetForNewGame() {
        score = 0
        lives = ChuckieData.initialLives
        levelIndex = 0
        bonus = 1000
        eggCollected = Array(repeating: false, count: 12)
        grainCollected = Array(repeating: false, count: 16)
        nextExtraLifeScore = ChuckieData.extraLifeInterval
    }

    public mutating func prepareLevel(_ lv: Int) {
        levelIndex = lv
        bonus = min(9, lv + 1) * 1000
        eggCollected = Array(repeating: false, count: 12)
        grainCollected = Array(repeating: false, count: 16)
    }
}

public enum AudioEvent: Equatable, Sendable {
    case step
    case ladder
    case jump(pitch: Int)
    case fall(pitch: Int)
    case egg
    case grain
    case bonusTick
    case deadTune
    case extraLife
}

public enum PickupKind: Sendable {
    case egg
    case grain
}

public struct PickupEvent: Sendable {
    public let kind: PickupKind
    public let x: Int
    public let y: Int
    public let points: Int

    public init(kind: PickupKind, x: Int, y: Int, points: Int) {
        self.kind = kind
        self.x = x
        self.y = y
        self.points = points
    }
}

public struct GameSnapshot: Sendable {
    public let phase: GamePhase
    public let activePlayer: Int
    public let totalPlayers: Int
    public let levelNumber: Int      // 1-based display
    public let roundNumber: Int      // 0-based
    public let scenarioIndex: Int    // 0..7
    public let score: Int
    public let highScore: Int
    public let lives: Int
    public let bonus: Int
    public let timer: Int
    public let clockStopped: Bool
    public let eggsRemaining: Int
    public let eggsTotal: Int
    public let duckLoose: Bool
    public let harryX: Int
    public let harryY: Int
    public let harryState: HarryState
}
