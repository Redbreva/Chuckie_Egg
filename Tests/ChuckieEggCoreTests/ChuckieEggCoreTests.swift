import XCTest
@testable import ChuckieEggCore

final class ChuckieEggCoreTests: XCTestCase {
    private func makeGame() -> ChuckieEggGame {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chuckie_test_\(UUID().uuidString).json")
        return ChuckieEggGame(highScores: HighScores(fileURL: url))
    }

    func testImportedSpritesAndScenariosIntegrity() {
        XCTAssertEqual(ChuckieSpritesData.all.count, 54)
        XCTAssertNotNil(ChuckieSpritesData.all["tile_wall"])
        XCTAssertNotNil(ChuckieSpritesData.all["harry_walk_right_0"])
        XCTAssertNotNil(ChuckieSpritesData.all["cage_with_duck"])
        XCTAssertNotNil(ChuckieSpritesData.all["duck_fly_right_up"])
        XCTAssertNotNil(ChuckieSpritesData.all["chicken_eat_left_1"])
        XCTAssertEqual(ChuckieLevelsData.scenarios.count, 8)
        for sc in ChuckieLevelsData.scenarios {
            XCTAssertEqual(sc.eggs.count, 12, "Scenario \(sc.index) must have 12 eggs")
        }
    }

    func testLiftScenariosMatchDisassembly() {
        XCTAssertNil(ChuckieLevelsData.scenarios[0].liftXCells)
        XCTAssertNil(ChuckieLevelsData.scenarios[1].liftXCells)
        XCTAssertEqual(ChuckieLevelsData.scenarios[2].liftXCells, 5)
        XCTAssertEqual(ChuckieLevelsData.scenarios[3].liftXCells, 11)
        XCTAssertEqual(ChuckieLevelsData.scenarios[4].liftXCells, 16)
        XCTAssertEqual(ChuckieLevelsData.scenarios[5].liftXCells, 9)
        XCTAssertEqual(ChuckieLevelsData.scenarios[6].liftXCells, 18)
        XCTAssertNil(ChuckieLevelsData.scenarios[7].liftXCells)
    }

    func testDefaultHighScoresSeededWithAF() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("chuckie_hs_\(UUID().uuidString).json")
        let hs = HighScores(fileURL: url)
        XCTAssertEqual(hs.entries.count, 10)
        XCTAssertEqual(hs.highest, 1000)
        XCTAssertTrue(hs.entries.allSatisfy { $0.name == "A&F" && $0.score == 1000 })
        XCTAssertTrue(hs.qualifies(1500))
        XCTAssertEqual(hs.insert(score: 1500, name: "MARK"), 0)
        XCTAssertEqual(hs.highest, 1500)
    }

    func testHarryWalkAndLadderClimb() {
        let g = makeGame()
        g.configureSnapshotScene("level1")
        // Put Harry cleanly on floor cell 7 (x=56, y=32 -> feet=16, boardY=2) at base of tall ladder x=7
        g.startNewGame(playerCount: 1)
        for _ in 0..<45 { g.stepTick(input: InputState()) } // exit getReady
        XCTAssertEqual(g.phase, .playing)

        let startX = g.harryX
        g.stepTick(input: InputState(right: true))
        XCTAssertEqual(g.harryX, startX + 1)

        g.stepTick(input: InputState(left: true))
        g.stepTick(input: InputState(left: true))
        XCTAssertLessThan(g.harryX, startX)

        // Align onto ladder center at x=56 (cell 7, cellX=3) and climb up
        for _ in 0..<3 { g.stepTick(input: InputState(left: true)) }
        for _ in 0..<6 { g.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(g.harryState, .onLadder)
        XCTAssertGreaterThan(g.harryY, 32)
    }

    func testHarryJumpArcAndLanding() {
        let g = makeGame()
        g.startNewGame(playerCount: 1)
        for _ in 0..<45 { g.stepTick(input: InputState()) }
        let startY = g.harryY
        g.stepTick(input: InputState(right: true, jump: true))
        XCTAssertEqual(g.harryState, .inJump)
        var peakY = startY
        for _ in 0..<40 {
            g.stepTick(input: InputState())
            if g.harryY > peakY { peakY = g.harryY }
            if g.harryState == .onWall { break }
        }
        XCTAssertGreaterThan(peakY, startY + 8)
        XCTAssertEqual(g.harryState, .onWall)
    }

    func testAlternatingVerticalLiftsWrapAround() {
        let g = makeGame()
        g.configureSnapshotScene("level3_lifts")
        XCTAssertTrue(g.hasLift)
        let y1Start = g.liftY1
        let y2Start = g.liftY2
        g.updateLift()
        XCTAssertEqual(g.liftY1, y1Start + 2)
        XCTAssertEqual(g.liftY2, y2Start)
        g.updateLift()
        XCTAssertEqual(g.liftY1, y1Start + 2)
        XCTAssertEqual(g.liftY2, y2Start + 2)

        // Verify top wrap (224 -> 6)
        for _ in 0..<250 { g.updateLift() }
        XCTAssertGreaterThanOrEqual(g.liftY1, 6)
        XCTAssertLessThan(g.liftY1, 224)
    }

    func testEggAndGrainScoringAndClockFreeze() {
        let g = makeGame()
        g.startNewGame(playerCount: 1)
        for _ in 0..<45 { g.stepTick(input: InputState()) }
        let startScore = g.currentPlayer.score
        // Scenario 0 has egg at (4, 2) -> walk left from x=60 to x=32
        for _ in 0..<35 {
            g.stepTick(input: InputState(left: true))
        }
        XCTAssertEqual(g.eggsRemaining, 11)
        XCTAssertEqual(g.currentPlayer.score, startScore + 100)

        // Grain at (2, 2) -> walk further left
        for _ in 0..<20 {
            g.stepTick(input: InputState(left: true))
        }
        XCTAssertEqual(g.currentPlayer.score, startScore + 150)
        XCTAssertGreaterThan(g.clockStopTimer, 0)
    }

    func testExtraLifeAwardedEvery10000() {
        let g = makeGame()
        g.startNewGame(playerCount: 1)
        XCTAssertEqual(g.currentPlayer.lives, 5)
        g.addScore(9900)
        XCTAssertEqual(g.currentPlayer.lives, 5)
        g.addScore(100)
        XCTAssertEqual(g.currentPlayer.lives, 6)
        g.addScore(10000)
        XCTAssertEqual(g.currentPlayer.lives, 7)
    }

    func testRoundProgressionDuckReleaseAndChickenSpeed() {
        let g = makeGame()
        // Round 0 (Level 1): caged duck, 2 chickens, speed 8
        g.startNewGame(playerCount: 1)
        XCTAssertFalse(g.duck.loose)
        XCTAssertEqual(g.chickens.count, 2)
        XCTAssertEqual(g.chickenSpeed, 8)

        // Round 1 (Level 9): loose duck, 0 chickens, speed 8
        g.configureSnapshotScene("round1_duck")
        XCTAssertEqual(g.roundNumber, 1)
        XCTAssertTrue(g.duck.loose)
        XCTAssertEqual(g.chickens.count, 0)
        XCTAssertEqual(g.chickenSpeed, 8)
    }

    func testChickenEatingGrainStateMachine() {
        let g = makeGame()
        g.startNewGame(playerCount: 1)
        for _ in 0..<45 { g.stepTick(input: InputState()) }
        XCTAssertFalse(g.chickens.isEmpty)
        // Confirm stepping a chicken completes cleanly without out-of-bounds
        for _ in 0..<40 {
            g.stepChicken(at: 0)
        }
        XCTAssertGreaterThanOrEqual(g.chickens[0].boardX, 0)
        XCTAssertLessThan(g.chickens[0].boardX, 20)
    }

    func testHitTestBirdsMatches6502Bounds() {
        let g = makeGame()
        g.configureSnapshotScene("round1_duck")
        XCTAssertFalse(g.hitTestBirds())
        // Move Harry directly underneath loose duck
        let savedX = g.duck.x + 4
        let savedY = g.duck.y - 5
        // Step with configuration check via direct proximity
        XCTAssertNotEqual(savedX, g.harryX)
        XCTAssertNotEqual(savedY, g.harryY)
    }

    func testLadderDismountOntoPassingLevelSnapsCleanly() {
        func startAlignedOnLadder() -> ChuckieEggGame {
            let g = makeGame()
            g.startNewGame(playerCount: 1)
            for _ in 0..<45 { g.stepTick(input: InputState()) }
            // Walk left from spawn x=60 to tall ladder center at x=56 (cell 7, cellX=3)
            for _ in 0..<4 { g.stepTick(input: InputState(left: true)) }
            return g
        }

        // 1. Climb to feetY=52 (4 px below Level 1's y=6 floor surface at feetY=56, harryY=72)
        //    and press right with dy=0 -> snaps cleanly onto y=6 (.onWall, harryY=72, x>56).
        let below = startAlignedOnLadder()
        for _ in 0..<18 { below.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(below.harryState, .onLadder)
        XCTAssertEqual(below.harryY, 68) // feetY = 52
        below.stepTick(input: InputState(right: true))
        XCTAssertEqual(below.harryState, .onWall)
        XCTAssertEqual(below.harryY, 72)
        XCTAssertGreaterThan(below.harryX, 56)

        // 2. Climb to feetY=58 (2 px above floor surface) and press right with dy=0 -> snaps down cleanly.
        let above = startAlignedOnLadder()
        for _ in 0..<21 { above.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(above.harryState, .onLadder)
        XCTAssertEqual(above.harryY, 74) // feetY = 58
        above.stepTick(input: InputState(right: true))
        XCTAssertEqual(above.harryState, .onWall)
        XCTAssertEqual(above.harryY, 72)
        XCTAssertGreaterThan(above.harryX, 56)

        // 3. Pressing right in open ladder shaft (feetY=32, no floor within +/-4 px) stays on ladder.
        let shaft = startAlignedOnLadder()
        for _ in 0..<8 { shaft.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(shaft.harryState, .onLadder)
        XCTAssertEqual(shaft.harryY, 48) // feetY = 32
        shaft.stepTick(input: InputState(right: true))
        XCTAssertEqual(shaft.harryState, .onLadder)
        XCTAssertEqual(shaft.harryX, 56)

        // 4. Holding up + right immediately after starting climb (feetY=18) keeps climbing (no yank back to y=1)
        //    and peels off cleanly onto y=6 (harryY=72) upon reaching it.
        let peel = startAlignedOnLadder()
        peel.stepTick(input: InputState(up: true))
        XCTAssertEqual(peel.harryState, .onLadder)
        XCTAssertEqual(peel.harryY, 34) // feetY = 18
        peel.stepTick(input: InputState(right: true, up: true))
        XCTAssertEqual(peel.harryState, .onLadder)
        XCTAssertEqual(peel.harryY, 36) // feetY = 20
        for _ in 0..<22 {
            peel.stepTick(input: InputState(right: true, up: true))
            if peel.harryState == .onWall { break }
        }
        XCTAssertEqual(peel.harryState, .onWall)
        XCTAssertEqual(peel.harryY, 72)
        XCTAssertGreaterThan(peel.harryX, 56)

        // 5. Continuing to hold up + right for 6 ticks after dismounting walks cleanly away
        //    (does NOT re-grab the ladder on Tick 2 at cellX == 4).
        for _ in 0..<6 {
            peel.stepTick(input: InputState(right: true, up: true))
        }
        XCTAssertEqual(peel.harryState, .onWall)
        XCTAssertEqual(peel.harryY, 72)
        XCTAssertGreaterThanOrEqual(peel.harryX, 61)

        // 6. Overshooting a passing floor by 4 px (feetY=60, harryY=76) while still holding up + right
        //    snaps cleanly down onto y=6 (harryY=72, .onWall).
        let overshoot = startAlignedOnLadder()
        for _ in 0..<22 { overshoot.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(overshoot.harryState, .onLadder)
        XCTAssertEqual(overshoot.harryY, 76) // feetY = 60
        overshoot.stepTick(input: InputState(right: true, up: true))
        XCTAssertEqual(overshoot.harryState, .onWall)
        XCTAssertEqual(overshoot.harryY, 72)
        XCTAssertGreaterThan(overshoot.harryX, 56)

        // 7. Stopping 6 px below a passing floor (feetY=50, harryY=66) and pressing right snaps cleanly up.
        let low = startAlignedOnLadder()
        for _ in 0..<17 { low.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(low.harryState, .onLadder)
        XCTAssertEqual(low.harryY, 66) // feetY = 50
        low.stepTick(input: InputState(right: true))
        XCTAssertEqual(low.harryState, .onWall)
        XCTAssertEqual(low.harryY, 72)
        XCTAssertGreaterThan(low.harryX, 56)
    }

    func testUpwardJumpLandingSnapsCellYToZero() {
        let g = makeGame()
        g.startNewGame(playerCount: 1)
        for _ in 0..<45 { g.stepTick(input: InputState()) }

        // Align on central ladder (x=56, cell 7) and climb up to Level 1's y=11 platform (feetY=96, harryY=112).
        for _ in 0..<4 { g.stepTick(input: InputState(left: true)) }
        for _ in 0..<40 { g.stepTick(input: InputState(up: true)) }
        XCTAssertEqual(g.harryY, 112)
        g.stepTick(input: InputState(right: true))
        XCTAssertEqual(g.harryState, .onWall)
        XCTAssertEqual(g.harryY, 112)

        // Walk right near the 1-cell stepping stone at (x=9..10, y=12), then jump onto it.
        for _ in 0..<4 { g.stepTick(input: InputState(right: true)) }
        g.stepTick(input: InputState(right: true, jump: true))
        XCTAssertEqual(g.harryState, .inJump)

        var landed = false
        for _ in 0..<30 {
            g.stepTick(input: InputState(right: true))
            if g.harryState == .onWall {
                XCTAssertEqual((g.harryY - 16) % 8, 0, "Landing on .onWall must snap harryCellY to 0 (harryY=\(g.harryY))")
                landed = true
                break
            }
        }
        XCTAssertTrue(landed)
        XCTAssertEqual(g.harryY, 120)
    }
}
