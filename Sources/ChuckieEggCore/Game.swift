import Foundation

/// Deterministic 33.33 Hz simulation of BBC Micro Chuckie Egg (Doug Anderson / A&F Software, 1983),
/// faithful to the verified 6502 code in ChuckieEgg_BBC_Disassembly.
public final class ChuckieEggGame {
    public private(set) var phase: GamePhase = .title
    public let highScores: HighScores

    // 1..4 player support mirroring &0500 64-byte state blocks
    public private(set) var totalPlayers: Int = 1
    public private(set) var activePlayer: Int = 0
    public private(set) var players: [PlayerProgress] = (0..<4).map { _ in PlayerProgress() }

    // Active level & board (20 x 25 cells, y = 0 bottom .. 24 top)
    public private(set) var levelIndex: Int = 0
    public private(set) var scenarioIndex: Int = 0
    public private(set) var roundNumber: Int = 0
    public private(set) var board: [UInt8] = Array(repeating: 0, count: 20 * 25)
    public private(set) var scenario: ScenarioDef = ChuckieLevelsData.scenarios[0]

    // Lift state (Scenarios 2-6 / Levels 3-7)
    public private(set) var hasLift: Bool = false
    public private(set) var liftX: Int = 0
    public private(set) var liftY1: Int = ChuckieData.liftInitialY1
    public private(set) var liftY2: Int = ChuckieData.liftInitialY2
    public private(set) var liftAlternator: Bool = false

    // Hen-House Harry state
    public private(set) var harryX: Int = ChuckieData.harrySpawnX
    public private(set) var harryY: Int = ChuckieData.harrySpawnY
    public private(set) var harryBoardX: Int = ChuckieData.harrySpawnBoardX
    public private(set) var harryBoardY: Int = ChuckieData.harrySpawnBoardY
    public private(set) var harryCellX: Int = 7
    public private(set) var harryCellY: Int = 0
    public private(set) var harryState: HarryState = .onWall
    public private(set) var harryFacing: Int = 1 // 1=right, -1=left, 0=climb
    public private(set) var harryFallFacing: Int = 1
    public private(set) var harryFallScaledVY: Int = 0
    public private(set) var harrySpriteName: String = "harry_walk_right_0"
    private var harryWalkFrame: Int = 0
    private var ladderOriginFloorY: Int? = nil
    private var ladderRegrabCooldown: Int = 0

    // Enemies
    public private(set) var chickens: [Chicken] = []
    public private(set) var chickenSpeed: Int = 8
    public private(set) var duck = Duck()
    private var currentChickenIdx: Int = 0
    private var birdsTimerCycle: Int = 0

    // Timer, bonus, counters
    public private(set) var timer: Int = ChuckieData.initialTimer
    public private(set) var clockStopTimer: Int = 0
    public private(set) var eggsRemaining: Int = 12
    public private(set) var tickCount: Int = 0
    public private(set) var phaseTimer: Int = 0
    public private(set) var deadFlag: Bool = false
    public private(set) var highScoreQueue: [Int] = []

    // Deterministic 32-bit LFSR RNG mirroring randomise (&871)
    private var rng: UInt32 = 0x7676_7676

    // Fixed-timestep accumulator (33.33 Hz)
    private var accumulator: Double = 0
    public private(set) var pendingAudio: [AudioEvent] = []
    public private(set) var pendingPickups: [PickupEvent] = []

    public init(highScores: HighScores = HighScores()) {
        self.highScores = highScores
        loadScenarioBoard(for: 0, playerIndex: 0)
    }

    public var currentPlayer: PlayerProgress {
        players[activePlayer]
    }

    public func consumeAudioEvents() -> [AudioEvent] {
        defer { pendingAudio.removeAll(keepingCapacity: true) }
        return pendingAudio
    }

    public func consumePickupEvents() -> [PickupEvent] {
        defer { pendingPickups.removeAll(keepingCapacity: true) }
        return pendingPickups
    }

    public var snapshot: GameSnapshot {
        let p = currentPlayer
        return GameSnapshot(
            phase: phase,
            activePlayer: activePlayer,
            totalPlayers: totalPlayers,
            levelNumber: levelIndex + 1,
            roundNumber: roundNumber,
            scenarioIndex: scenarioIndex,
            score: p.score,
            highScore: max(p.score, highScores.highest),
            lives: p.lives,
            bonus: p.bonus,
            timer: timer,
            clockStopped: clockStopTimer > 0,
            eggsRemaining: eggsRemaining,
            eggsTotal: 12,
            duckLoose: duck.loose,
            harryX: harryX,
            harryY: harryY,
            harryState: harryState
        )
    }

    // MARK: Lifecycle

    public func startNewGame(playerCount: Int = 1) {
        totalPlayers = max(1, min(ChuckieData.maxPlayers, playerCount))
        for i in 0..<ChuckieData.maxPlayers {
            players[i].resetForNewGame()
        }
        activePlayer = 0
        highScoreQueue = []
        setupCurrentLevel()
        phase = .getReady
        phaseTimer = 42 // ~1.25 s Get Ready card
    }

    public func togglePause() {
        if phase == .playing {
            phase = .paused
        } else if phase == .paused {
            phase = .playing
        }
    }

    public func abandonToHighScoreOrTitle() {
        if phase == .title || phase == .gameOver || phase == .highScoreEntry {
            phase = .title
            return
        }
        highScoreQueue = []
        for i in 0..<totalPlayers where highScores.qualifies(players[i].score) {
            highScoreQueue.append(i)
        }
        if let first = highScoreQueue.first {
            activePlayer = first
            phase = .highScoreEntry
        } else {
            phase = .title
        }
    }

    public func submitHighScore(name: String) {
        highScores.insert(score: players[activePlayer].score, name: name)
        if !highScoreQueue.isEmpty { highScoreQueue.removeFirst() }
        if let next = highScoreQueue.first {
            activePlayer = next
            phase = .highScoreEntry
        } else {
            phase = .title
        }
    }

    public func returnToTitle() {
        phase = .title
    }

    // MARK: Level Initialization

    private func setupCurrentLevel() {
        let p = players[activePlayer]
        levelIndex = p.levelIndex
        scenarioIndex = levelIndex & 7
        roundNumber = levelIndex >> 3
        scenario = ChuckieLevelsData.scenarios[scenarioIndex]

        duck = Duck()
        duck.loose = (roundNumber >= ChuckieData.duckReleaseRound)

        birdsTimerCycle = 0
        currentChickenIdx = 0
        chickenSpeed = (roundNumber < 4) ? 8 : 5
        clockStopTimer = 0
        timer = ChuckieData.initialTimer
        deadFlag = false
        rng = 0x7676_7676

        loadScenarioBoard(for: levelIndex, playerIndex: activePlayer)

        // Lifts (Scenarios 2-6 / Levels 3-7)
        if let lx = scenario.liftXCells {
            hasLift = true
            liftX = lx * 8
            liftY1 = ChuckieData.liftInitialY1
            liftY2 = ChuckieData.liftInitialY2
            liftAlternator = false
        } else {
            hasLift = false
            liftX = 0
        }

        // Chickens by round (verified from init_mobile_things lines 3794-3803)
        let count: Int
        if roundNumber == 1 {
            count = 0
        } else if roundNumber >= 3 {
            count = min(5, scenario.chickens.count)
        } else {
            count = min(scenario.baseChickenCount, scenario.chickens.count)
        }
        chickens = (0..<count).map { i in
            let sp = scenario.chickens[i]
            return Chicken(
                id: i,
                x: sp.x * 8,
                y: sp.y * 8 + 20,
                boardX: sp.x,
                boardY: sp.y,
                state: .chooseDir,
                dir: .right,
                spriteIndex: 0
            )
        }

        // Hen-House Harry spawn (x=60, y=32, cell 7,2)
        harryX = ChuckieData.harrySpawnX
        harryY = ChuckieData.harrySpawnY
        harryBoardX = ChuckieData.harrySpawnBoardX
        harryBoardY = ChuckieData.harrySpawnBoardY
        harryCellX = harryX & 7
        harryCellY = 0
        harryState = .onWall
        harryFacing = 1
        harryFallFacing = 1
        harryFallScaledVY = 0
        harryWalkFrame = 0
        harrySpriteName = "harry_walk_right_0"
        ladderOriginFloorY = nil
        ladderRegrabCooldown = 0
    }

    private func loadScenarioBoard(for lv: Int, playerIndex: Int) {
        let sc = ChuckieLevelsData.scenarios[lv & 7]
        board = Array(repeating: 0, count: 20 * 25)
        for w in sc.walls {
            for x in w.x0...w.x1 {
                writeBoard(x: x, y: w.y, value: 1)
            }
        }
        for lad in sc.ladders {
            for y in lad.y0...lad.y1 {
                let prev = readBoard(x: lad.x, y: y)
                writeBoard(x: lad.x, y: y, value: prev | 2)
            }
        }
        var remaining = 0
        let p = players[playerIndex]
        for (i, egg) in sc.eggs.enumerated() where !p.eggCollected[i] {
            writeBoard(x: egg.x, y: egg.y, value: UInt8((i << 4) | 4))
            remaining += 1
        }
        for (i, gr) in sc.grain.enumerated() where i < p.grainCollected.count && !p.grainCollected[i] {
            writeBoard(x: gr.x, y: gr.y, value: UInt8((i << 4) | 8))
        }
        eggsRemaining = remaining
    }

    // MARK: Fixed Timestep

    public func advance(dt: Double, input: InputState) {
        guard phase != .paused, phase != .title, phase != .gameOver, phase != .highScoreEntry else { return }
        accumulator += min(dt, 0.1)
        let step = ChuckieData.tickInterval
        while accumulator >= step {
            accumulator -= step
            stepTick(input: input)
            if phase == .paused || phase == .gameOver || phase == .highScoreEntry {
                accumulator = 0
                break
            }
        }
    }

    public func stepTick(input: InputState) {
        tickCount += 1
        switch phase {
        case .getReady:
            phaseTimer -= 1
            if phaseTimer <= 0 {
                phase = .playing
            }
        case .playing:
            updatePlaying(input: input)
        case .bonusCount:
            updateBonusCount()
        case .harryDying:
            phaseTimer -= 1
            if phaseTimer <= 0 {
                finishDeath()
            }
        default:
            break
        }
    }

    private func updatePlaying(input: InputState) {
        updateHarry(input: input)
        updateLift()
        updateBirdsAndTimers()
        if hitTestBirds() || harryY < ChuckieData.deathFloorY + 1 || deadFlag {
            triggerDeath()
            return
        }
        if eggsRemaining == 0 {
            phase = .bonusCount
            phaseTimer = 0
        }
    }

    private func updateBonusCount() {
        if players[activePlayer].bonus > 0 {
            let take = min(ChuckieData.bonusTickPoints, players[activePlayer].bonus)
            players[activePlayer].bonus -= take
            addScore(take)
            if players[activePlayer].bonus % 50 == 0 {
                pendingAudio.append(.bonusTick)
            }
        } else {
            let nextLv = players[activePlayer].levelIndex + 1
            players[activePlayer].prepareLevel(nextLv)
            setupCurrentLevel()
            phase = .playing
        }
    }

    private func triggerDeath() {
        deadFlag = true
        phase = .harryDying
        phaseTimer = 46 // ~1.4 s matching dead_tune duration
        pendingAudio.append(.deadTune)
    }

    private func finishDeath() {
        players[activePlayer].lives -= 1
        let aliveCount = (0..<totalPlayers).filter { players[$0].lives > 0 }.count
        if aliveCount == 0 {
            highScoreQueue = []
            for i in 0..<totalPlayers where highScores.qualifies(players[i].score) {
                highScoreQueue.append(i)
            }
            if let first = highScoreQueue.first {
                activePlayer = first
                phase = .highScoreEntry
            } else {
                phase = .gameOver
            }
            return
        }
        // Rotate to next living player
        if totalPlayers > 1 {
            var next = (activePlayer + 1) % totalPlayers
            while players[next].lives <= 0 {
                next = (next + 1) % totalPlayers
            }
            activePlayer = next
        }
        setupCurrentLevel()
        phase = .getReady
        phaseTimer = 40
    }

    // MARK: Harry Physics (faithful to update_harry lines 1410-2015)

    private func updateHarry(input: InputState) {
        var dx = (input.right ? 1 : 0) - (input.left ? 1 : 0)
        var dy = ((input.up ? 1 : 0) - (input.down ? 1 : 0)) * 2
        let jumpPressed = input.jump

        // Keep cell coords synced with pixel position (harry_y = top of 16px sprite; feet at harry_y - 16)
        harryBoardX = max(0, min(19, (harryX + 3) / 8))
        harryCellX = (harryX + 3) & 7
        let feetY = harryY - 16
        harryBoardY = feetY / 8
        harryCellY = feetY & 7

        if ladderRegrabCooldown > 0 {
            if dx == 0 {
                ladderRegrabCooldown = 0
            } else {
                ladderRegrabCooldown -= 1
            }
        }

        switch harryState {
        case .onWall:
            if jumpPressed {
                startJump(dx: dx)
                return
            }
            if ladderRegrabCooldown == 0 && dy != 0 && (harryCellX >= 2 && harryCellX <= 4) {
                let targetCell = (dy > 0)
                    ? readBoard(x: harryBoardX, y: harryBoardY + 2)
                    : readBoard(x: harryBoardX, y: harryBoardY - 1)
                if (targetCell & 2) != 0 {
                    // Gently snap onto ladder center x
                    ladderOriginFloorY = harryBoardY
                    harryX = harryBoardX * 8
                    harryBoardX = max(0, min(19, (harryX + 3) / 8))
                    harryCellX = 3
                    harryState = .onLadder
                    harryFacing = 0
                    applyHarryMove(dx: 0, dy: dy)
                    return
                }
            }
            dy = 0
            // Step off edge -> falling
            let nextFootX = max(0, min(159, harryX + 3 + dx))
            let belowWall = (readBoard(x: nextFootX / 8, y: harryBoardY - 1) & 1) != 0
            if !belowWall {
                harryFallFacing = dx != 0 ? dx : harryFacing
                harryFallScaledVY = (dx != 0) ? 1 : 0
                harryState = .falling
                applyHarryMove(dx: dx, dy: -1)
                return
            }
            if isHorizontalBlocked(dx: dx) { dx = 0 }
            if dx != 0 { harryFacing = dx }
            applyHarryMove(dx: dx, dy: 0)

        case .onLadder:
            if jumpPressed {
                ladderOriginFloorY = nil
                startJump(dx: dx)
                return
            }
            if let origin = ladderOriginFloorY, (dy == 0 || abs(feetY - (origin * 8)) >= 8) {
                ladderOriginFloorY = nil
            }
            if dx != 0, let targetBoardY = ladderDismountTargetY(feetY: feetY, dy: dy) {
                harryY = targetBoardY * 8 + 16
                harryBoardY = targetBoardY
                harryCellY = 0
                harryState = .onWall
                harryFacing = dx
                ladderOriginFloorY = nil
                ladderRegrabCooldown = 10
                let stepDx = isHorizontalBlocked(dx: dx) ? 0 : dx
                applyHarryMove(dx: stepDx, dy: 0)
                return
            }
            dx = 0
            if dy != 0 && harryCellY == 0 {
                if dy > 0 && (readBoard(x: harryBoardX, y: harryBoardY + 2) & 2) == 0 {
                    dy = 0
                } else if dy < 0 && (readBoard(x: harryBoardX, y: harryBoardY - 1) & 2) == 0 {
                    dy = 0
                }
            }
            harryFacing = 0
            applyHarryMove(dx: 0, dy: dy)

        case .inJump:
            dx = harryFallFacing
            let vyIdx = min(6, harryFallScaledVY >> 2)
            dy = 2 - vyIdx
            harryFallScaledVY += 1
            if harryY >= 220 {
                dy = -1
                harryFallScaledVY = 12
                if tryAttachLift(dy: dy) { return }
                applyHarryMove(dx: dx, dy: dy)
                return
            }
            // Grab ladder mid-jump if holding up/down near ladder center (with even-parity snap per 6502)
            if (harryCellX >= 2 && harryCellX <= 4) && input.up {
                let above = readBoard(x: harryBoardX, y: harryBoardY + 1)
                let above2 = readBoard(x: harryBoardX, y: harryBoardY + 2)
                if (above & 2) != 0 || (harryCellY >= 4 && (above2 & 2) != 0) {
                    harryX = harryBoardX * 8
                    harryState = .onLadder
                    harryFacing = 0
                    let adjDy = (((harryCellY + dy) & 1) != 0) ? (dy + 1) : dy
                    applyHarryMove(dx: 0, dy: adjDy)
                    return
                }
            }
            if (harryCellX >= 2 && harryCellX <= 4) && input.down {
                if (readBoard(x: harryBoardX, y: harryBoardY) & 2) != 0 &&
                    (readBoard(x: harryBoardX, y: harryBoardY + 1) & 2) != 0 {
                    harryX = harryBoardX * 8
                    harryState = .onLadder
                    harryFacing = 0
                    let adjDy = (((harryCellY + dy) & 1) != 0) ? (dy - 1) : dy
                    applyHarryMove(dx: 0, dy: adjDy)
                    return
                }
            }
            // Landing on wall below when descending
            let nextCellY = harryCellY + dy
            if dy < 0 && nextCellY <= 0 {
                if (readBoard(x: harryBoardX, y: harryBoardY - 1) & 1) != 0 {
                    harryState = .onWall
                    dy = -harryCellY
                    applyHarryMove(dx: dx, dy: dy)
                    return
                }
            }
            if dy > 0 && nextCellY >= 8 && (readBoard(x: harryBoardX, y: harryBoardY) & 1) != 0 {
                harryState = .onWall
                dy = 8 - harryCellY
                applyHarryMove(dx: dx, dy: dy)
                return
            }
            if tryAttachLift(dy: dy) { return }
            if isHorizontalBlocked(dx: dx) {
                dx = -dx
                harryFallFacing = dx
            }
            applyHarryMove(dx: dx, dy: dy)

        case .falling:
            harryFallScaledVY += 1
            if harryFallScaledVY < 4 {
                dx = harryFallFacing
                dy = -1
            } else {
                dx = 0
                dy = -min(3, harryFallScaledVY >> 2)
            }
            let nextCellY = harryCellY + dy
            if nextCellY <= 0 {
                if (readBoard(x: harryBoardX, y: harryBoardY - 1) & 1) != 0 {
                    harryState = .onWall
                    dy = -harryCellY
                    applyHarryMove(dx: dx, dy: dy)
                    return
                }
            }
            if tryAttachLift(dy: dy) { return }
            applyHarryMove(dx: dx, dy: dy)

        case .onLift:
            if jumpPressed {
                startJump(dx: dx)
                return
            }
            if !hasLift || harryX < liftX - 1 || harryX > liftX + 9 {
                harryFallScaledVY = 0
                harryFallFacing = 0
                harryState = .falling
                applyHarryMove(dx: dx, dy: -1)
                return
            }
            // Track whichever lift is under Harry's feet (feetY = harryY - 16)
            let feet = harryY - 16
            let d1 = abs(feet - (liftY1 + 1))
            let d2 = abs(feet - (liftY2 + 1))
            let onOne = d1 <= d2
            let liftStep = (onOne && !liftAlternator) || (!onOne && liftAlternator) ? ChuckieData.liftStepY : 0
            if dx != 0 { harryFacing = dx }
            let targetLiftY = onOne ? liftY1 : liftY2
            let nextFeet = targetLiftY + 1 + liftStep
            dy = nextFeet - feet
            applyHarryMove(dx: dx, dy: dy)
            // Ride wraparound -> die if carried off bottom or past top ceiling
            if harryY >= 244 {
                harryState = .falling
                harryFallScaledVY = 0
                harryFallFacing = 0
            }
        }
    }

    private func startJump(dx: Int) {
        harryFallScaledVY = 0
        harryState = .inJump
        harryFallFacing = dx
        if dx != 0 { harryFacing = dx }
        let dy = 2
        if isHorizontalBlocked(dx: harryFallFacing) {
            harryFallFacing = -harryFallFacing
        }
        applyHarryMove(dx: harryFallFacing, dy: dy)
    }

    private func tryAttachLift(dy: Int) -> Bool {
        guard hasLift else { return false }
        guard harryX >= liftX - 1 && harryX <= liftX + 9 else { return false }
        let hi = harryY - 17
        let lo = hi - 2 + dy
        for ly in [liftY1, liftY2] {
            if ly >= lo && ly <= hi + 2 {
                harryY = ly + 17
                harryFallScaledVY = 0
                harryState = .onLift
                return true
            }
        }
        return false
    }

    private func ladderDismountTargetY(feetY: Int, dy: Int) -> Int? {
        let candidates = [harryBoardY - 1, harryBoardY, harryBoardY + 1]
        var bestY: Int?
        var bestAbsDelta = Int.max
        let tiePrefer = (dy > 0) ? (harryBoardY + 1) : harryBoardY

        for candidateBoardY in candidates {
            guard candidateBoardY >= 1,
                  (readBoard(x: harryBoardX, y: candidateBoardY - 1) & 1) != 0 else {
                continue
            }
            let delta = candidateBoardY * 8 - feetY
            guard abs(delta) <= 6 else { continue }
            if candidateBoardY == ladderOriginFloorY {
                if dy > 0 && delta < 0 { continue }
                if dy < 0 && delta > 0 { continue }
            }

            let absDelta = abs(delta)
            if absDelta < bestAbsDelta || (absDelta == bestAbsDelta && candidateBoardY == tiePrefer) {
                bestAbsDelta = absDelta
                bestY = candidateBoardY
            }
        }
        return bestY
    }

    private func isHorizontalBlocked(dx: Int) -> Bool {
        guard dx != 0 else { return false }
        let nextX = harryX + dx
        if nextX < 0 || nextX > 152 { return true }
        let checkCellX = (dx > 0) ? ((nextX + 6) / 8) : (nextX / 8)
        let bodyCell = readBoard(x: checkCellX, y: harryBoardY)
        return (bodyCell & 1) != 0 && harryCellY > 0
    }

    private func applyHarryMove(dx: Int, dy: Int) {
        harryX = max(0, min(152, harryX + dx))
        harryY = max(0, min(244, harryY + dy))
        harryBoardX = max(0, min(19, (harryX + 3) / 8))
        harryCellX = (harryX + 3) & 7
        let feetY = max(0, harryY - 16)
        harryBoardY = feetY / 8
        harryCellY = feetY & 7

        // Animation frame & authentic motion SFX
        let moving = (dx != 0 || dy != 0)
        if moving {
            harryWalkFrame = (harryWalkFrame + 1) % 6
            let f = harryWalkFrame / 2
            switch harryState {
            case .onLadder:
                harrySpriteName = "harry_climb_\(f)"
            case .inJump, .falling:
                harrySpriteName = (harryFacing < 0) ? "harry_walk_left_1" : "harry_walk_right_1"
            default:
                harrySpriteName = (harryFacing < 0) ? "harry_walk_left_\(f)" : "harry_walk_right_\(f)"
            }
            if (birdsTimerCycle & 1) == 0 {
                switch harryState {
                case .onWall, .onLift:
                    if dx != 0 { pendingAudio.append(.step) }
                case .onLadder:
                    pendingAudio.append(.ladder)
                case .inJump:
                    let p = (harryFallScaledVY < 11) ? (0x96 + 2 * harryFallScaledVY) : (0xBE - 2 * harryFallScaledVY)
                    pendingAudio.append(.jump(pitch: p))
                case .falling:
                    pendingAudio.append(.fall(pitch: 0x6E - 2 * harryFallScaledVY))
                }
            }
        }

        // Check egg / grain pickups at Harry's feet cell (and body cell)
        checkPickup(x: harryBoardX, y: harryBoardY)
        checkPickup(x: harryBoardX, y: harryBoardY + 1)
    }

    private func checkPickup(x: Int, y: Int) {
        let cell = readBoard(x: x, y: y)
        if (cell & 4) != 0 {
            let eggIdx = Int(cell >> 4)
            writeBoard(x: x, y: y, value: cell & 0x03)
            if eggIdx < players[activePlayer].eggCollected.count {
                players[activePlayer].eggCollected[eggIdx] = true
            }
            eggsRemaining = max(0, eggsRemaining - 1)
            let pts = min(10, (levelIndex >> 2) + 1) * 100
            addScore(pts)
            pendingAudio.append(.egg)
            pendingPickups.append(PickupEvent(kind: .egg, x: x, y: y, points: pts))
        } else if (cell & 8) != 0 {
            let grainIdx = Int(cell >> 4)
            writeBoard(x: x, y: y, value: cell & 0x03)
            if grainIdx < players[activePlayer].grainCollected.count {
                players[activePlayer].grainCollected[grainIdx] = true
            }
            addScore(ChuckieData.grainPoints)
            clockStopTimer = ChuckieData.grainClockStopTicks
            pendingAudio.append(.grain)
            pendingPickups.append(PickupEvent(kind: .grain, x: x, y: y, points: ChuckieData.grainPoints))
        }
    }

    // MARK: Lifts (update_lift lines 2174-2220)

    public func updateLift() {
        guard hasLift else { return }
        if !liftAlternator {
            liftY1 += ChuckieData.liftStepY
            if liftY1 >= ChuckieData.liftWrapTopY { liftY1 = ChuckieData.liftWrapResetY }
        } else {
            liftY2 += ChuckieData.liftStepY
            if liftY2 >= ChuckieData.liftWrapTopY { liftY2 = ChuckieData.liftWrapResetY }
        }
        liftAlternator.toggle()
    }

    // MARK: Birds & Timers (update_birds_timers lines 2277-2680)

    private func updateBirdsAndTimers() {
        birdsTimerCycle += 1
        if birdsTimerCycle == 8 {
            birdsTimerCycle = 0
            updateDuck()
        } else if birdsTimerCycle == 4 {
            updateTimer()
        } else {
            updateOneChicken()
        }
    }

    private func updateDuck() {
        guard duck.loose else {
            // Flap gently inside cage on title/Round 0
            duck.directionFlap ^= 1
            return
        }
        var faceBits = 0
        if duck.x + 4 < harryX {
            duck.vx = min(5, duck.vx + 1)
            faceBits = 0
        } else {
            duck.vx = max(-5, duck.vx - 1)
            faceBits = 2
        }
        if harryY + 4 >= duck.y {
            duck.vy = min(5, duck.vy + 1)
        } else {
            duck.vy = max(-5, duck.vy - 1)
        }
        if duck.y + duck.vy < 40 { duck.vy = -duck.vy }
        if duck.x + duck.vx >= 144 || duck.x + duck.vx < 0 { duck.vx = -duck.vx }
        duck.x = max(0, min(144, duck.x + duck.vx))
        duck.y = max(40, min(232, duck.y + duck.vy))
        duck.directionFlap = ((duck.directionFlap & 1) ^ 1) | faceBits
    }

    private func updateTimer() {
        if clockStopTimer > 0 {
            clockStopTimer -= 1
            return
        }
        timer -= 1
        if timer <= 0 {
            timer = 0
            deadFlag = true
            return
        }
        if timer % 5 == 0 && players[activePlayer].bonus > 0 {
            players[activePlayer].bonus = max(0, players[activePlayer].bonus - ChuckieData.bonusTickPoints)
        }
    }

    private func updateOneChicken() {
        currentChickenIdx -= 1
        if currentChickenIdx < 0 {
            currentChickenIdx = chickenSpeed
        }
        guard currentChickenIdx < chickens.count else { return }
        stepChicken(at: currentChickenIdx)
    }

    public func stepChicken(at i: Int) {
        var ch = chickens[i]
        switch ch.state {
        case .chooseDir:
            var options: ChickenDir = []
            if (readBoard(x: ch.boardX - 1, y: ch.boardY - 1) & 1) != 0 { options.insert(.left) }
            if (readBoard(x: ch.boardX + 1, y: ch.boardY - 1) & 1) != 0 { options.insert(.right) }
            if (readBoard(x: ch.boardX, y: ch.boardY - 1) & 2) != 0 { options.insert(.down) }
            if (readBoard(x: ch.boardX, y: ch.boardY + 2) & 2) != 0 { options.insert(.up) }

            let chosen: ChickenDir
            let bits = [ChickenDir.left, .right, .up, .down].filter { options.contains($0) }
            if bits.isEmpty {
                chosen = ch.dir
            } else if bits.count == 1 {
                chosen = bits[0]
            } else {
                // Prefer not reversing direction unless forced
                let opp: ChickenDir = (ch.dir == .left) ? .right : (ch.dir == .right ? .left : (ch.dir == .up ? .down : .up))
                let nonRev = bits.filter { $0 != opp }
                let pool = nonRev.isEmpty ? bits : nonRev
                chosen = pool[Int(nextRand() % UInt32(pool.count))]
            }
            ch.dir = chosen

            // Check adjacent grain to stop & eat!
            if chosen == .left && (readBoard(x: ch.boardX - 1, y: ch.boardY) & 8) != 0 {
                ch.state = .eatGoDown
                ch.spriteIndex = 8
                chickens[i] = ch
                return
            } else if chosen == .right && (readBoard(x: ch.boardX + 1, y: ch.boardY) & 8) != 0 {
                ch.state = .eatGoDown
                ch.spriteIndex = 6
                chickens[i] = ch
                return
            }
            advanceChickenMove(&ch)

        case .midMove:
            advanceChickenMove(&ch)

        case .eatGoDown:
            ch.state = .eatConsume
            ch.spriteIndex = (ch.dir == .left) ? 8 : 6

        case .eatConsume:
            let tx = (ch.dir == .left) ? ch.boardX - 1 : ch.boardX + 1
            let cell = readBoard(x: tx, y: ch.boardY)
            if (cell & 8) != 0 {
                let gi = Int(cell >> 4)
                writeBoard(x: tx, y: ch.boardY, value: cell & 0x03)
                if gi < players[activePlayer].grainCollected.count {
                    players[activePlayer].grainCollected[gi] = true
                }
            }
            ch.state = .eatComeUp
            ch.spriteIndex = (ch.dir == .left) ? 9 : 7

        case .eatComeUp:
            ch.state = .eatFinish
            ch.spriteIndex = (ch.dir == .left) ? 8 : 6

        case .eatFinish:
            ch.state = .chooseDir
            ch.spriteIndex = (ch.dir == .left) ? 2 : 0
        }
        chickens[i] = ch
    }

    private func advanceChickenMove(_ ch: inout Chicken) {
        let baseIdx: Int
        if ch.dir == .left {
            ch.x -= 4
            if ch.state == .midMove { ch.boardX -= 1 }
            baseIdx = 2
        } else if ch.dir == .right {
            ch.x += 4
            if ch.state == .midMove { ch.boardX += 1 }
            baseIdx = 0
        } else if ch.dir == .up {
            ch.y += 4
            if ch.state == .midMove { ch.boardY += 1 }
            baseIdx = 4
        } else {
            ch.y -= 4
            if ch.state == .midMove { ch.boardY -= 1 }
            baseIdx = 4
        }
        ch.state = (ch.state == .chooseDir) ? .midMove : .chooseDir
        ch.spriteIndex = baseIdx + (ch.state == .midMove ? 1 : 0)
    }

    // MARK: Hitboxes (verified from hit_test_birds lines 2740-2792)

    public func hitTestBirds() -> Bool {
        for ch in chickens {
            let dx = ch.x - harryX
            let dy = ch.y - 1 - harryY
            if dx >= -5 && dx <= 5 && dy >= -14 && dy <= 14 {
                return true
            }
        }
        if duck.loose {
            let dx = (duck.x + 4) - harryX
            let dy = (duck.y - 5) - harryY
            if dx >= -5 && dx <= 5 && dy >= -14 && dy <= 14 {
                return true
            }
        }
        return false
    }

    // MARK: Scoring & Board Helpers

    public func addScore(_ pts: Int) {
        players[activePlayer].score += pts
        while players[activePlayer].score >= players[activePlayer].nextExtraLifeScore {
            players[activePlayer].lives += 1
            players[activePlayer].nextExtraLifeScore += ChuckieData.extraLifeInterval
            pendingAudio.append(.extraLife)
        }
    }

    public func readBoard(x: Int, y: Int) -> UInt8 {
        guard x >= 0 && x < 20 && y >= 0 && y < 25 else { return 0 }
        return board[y * 20 + x]
    }

    public func writeBoard(x: Int, y: Int, value: UInt8) {
        guard x >= 0 && x < 20 && y >= 0 && y < 25 else { return }
        board[y * 20 + x] = value
    }

    // MARK: Snapshot Presets

    public func configureSnapshotScene(_ kind: String) {
        startNewGame(playerCount: 1)
        phase = .playing
        switch kind {
        case "level1":
            players[0].score = 1250
            harryX = 56; harryY = 64
            harrySpriteName = "harry_climb_1"
        case "level3_lifts":
            players[0].prepareLevel(2)
            players[0].score = 4850
            setupCurrentLevel()
            liftY1 = 56; liftY2 = 138
            harryX = liftX + 2; harryY = liftY1 + 17
            harryState = .onLift
            harrySpriteName = "harry_walk_right_0"
            phase = .playing
        case "round1_duck":
            players[0].prepareLevel(8)
            players[0].score = 11400
            players[0].lives = 6
            setupCurrentLevel()
            duck.x = 92; duck.y = 148; duck.directionFlap = 3
            harryX = 48; harryY = 72
            phase = .playing
        case "paused":
            configureSnapshotScene("level1")
            phase = .paused
        default:
            break
        }
    }

    private func nextRand() -> UInt32 {
        rng ^= rng << 13
        rng ^= rng >> 17
        rng ^= rng << 5
        return rng
    }
}
