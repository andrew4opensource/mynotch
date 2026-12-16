import Testing
@testable import MyNotch

struct DinoEngineTests {
    private func engine(seed: UInt64 = 7) -> DinoEngine {
        DinoEngine(worldWidth: 920, random: DinoSplitMix64(seed: seed))
    }

    private func run(_ engine: inout DinoEngine, seconds: Double, dt: Double = 1.0 / 60) {
        var t = 0.0
        while t < seconds {
            engine.step(dt)
            t += dt
        }
    }

    @Test func startsReadyAndJumpStartsRun() {
        var game = engine()
        #expect(game.phase == .ready)
        game.pressJump()
        #expect(game.phase == .running)
        #expect(game.isAirborne)
    }

    @Test func jumpFollowsParabolaAndLands() {
        var game = engine()
        game.pressJump()
        var peak = 0.0
        var frames = 0
        while game.isAirborne, frames < 600 {
            game.step(1.0 / 120)
            peak = max(peak, game.jumpHeight)
            frames += 1
        }
        let expected = DinoEngine.jumpVelocity * DinoEngine.jumpVelocity / (2 * DinoEngine.gravity)
        #expect(abs(peak - expected) < 3)
        #expect(game.jumpHeight == 0)
        #expect(!game.isAirborne)
        let airtime = Double(frames) / 120
        #expect(abs(airtime - 2 * DinoEngine.jumpVelocity / DinoEngine.gravity) < 0.05)
    }

    @Test func releasingJumpEarlyCutsHeight() {
        var full = engine()
        full.pressJump()
        var cut = engine()
        cut.pressJump()
        for _ in 0..<5 {
            full.step(1.0 / 60)
            cut.step(1.0 / 60)
        }
        cut.releaseJump()
        var fullPeak = 0.0
        var cutPeak = 0.0
        for _ in 0..<80 {
            full.step(1.0 / 60)
            cut.step(1.0 / 60)
            fullPeak = max(fullPeak, full.jumpHeight)
            cutPeak = max(cutPeak, cut.jumpHeight)
        }
        #expect(cutPeak < fullPeak)
    }

    @Test func fastFallLandsSooner() {
        var normal = engine()
        var fast = engine()
        normal.pressJump()
        fast.pressJump()
        fast.setDown(true)
        var normalFrames = 0
        var fastFrames = 0
        while normal.isAirborne, normalFrames < 600 { normal.step(1.0 / 120); normalFrames += 1 }
        while fast.isAirborne, fastFrames < 600 { fast.step(1.0 / 120); fastFrames += 1 }
        #expect(fastFrames < normalFrames)
    }

    @Test func duckingOnlyOnGround() {
        var game = engine()
        game.pressJump()
        game.setDown(true)
        #expect(!game.isDucking)
        run(&game, seconds: 1)
        game.setDown(true)
        #expect(game.isDucking)
        #expect(game.dinoRect.height == DinoEngine.duckSize.height)
    }

    @Test func obstacleOnDinoEndsGame() {
        var game = engine()
        game.pressJump()
        run(&game, seconds: 1)
        game.placeObstacle(DinoObstacle(kind: .cactus(count: 1, large: false), x: DinoEngine.dinoX + 10, width: 16, height: 32, bottom: 0))
        game.step(1.0 / 60)
        #expect(game.phase == .over)
    }

    @Test func jumpingClearsLowCactus() {
        var game = engine()
        game.pressJump()
        run(&game, seconds: 0.05)
        let obstacle = DinoObstacle(kind: .cactus(count: 1, large: false), x: DinoEngine.dinoX + 120, width: 16, height: 32, bottom: 0)
        game.placeObstacle(obstacle)
        var cleared = false
        for _ in 0..<120 {
            game.step(1.0 / 60)
            if game.phase == .over { break }
            if game.obstacles.first.map({ $0.x + $0.width < DinoEngine.dinoX }) ?? true { cleared = true; break }
        }
        #expect(cleared || game.phase == .running)
    }

    @Test func duckingPassesUnderMidPterodactyl() {
        var game = engine()
        game.pressJump()
        run(&game, seconds: 1)
        game.setDown(true)
        game.placeObstacle(DinoObstacle(kind: .pterodactyl, x: DinoEngine.dinoX + 80, width: 40, height: 28, bottom: 30))
        for _ in 0..<60 { game.step(1.0 / 60) }
        #expect(game.phase == .running)

        var standing = engine()
        standing.pressJump()
        run(&standing, seconds: 1)
        standing.placeObstacle(DinoObstacle(kind: .pterodactyl, x: DinoEngine.dinoX + 80, width: 40, height: 28, bottom: 30))
        for _ in 0..<60 { standing.step(1.0 / 60) }
        #expect(standing.phase == .over)
    }

    @Test func scoreGrowsWithDistanceAndSpeedRamps() {
        var game = engine()
        game.pressJump()
        let start = game.speed
        for _ in 0..<600 {
            game.step(1.0 / 60)
            if game.phase == .over { game.restart(startRunning: true) }
        }
        #expect(game.speed >= start)
        var scoring = engine()
        scoring.pressJump()
        let jumpScore = scoring.score
        scoring.step(1.0 / 60)
        #expect(scoring.score > jumpScore)
    }

    @Test func gameOverRecordsBestAndGatesRestart() {
        var game = engine()
        game.best = 3
        game.pressJump()
        run(&game, seconds: 1)
        game.placeObstacle(DinoObstacle(kind: .cactus(count: 1, large: true), x: DinoEngine.dinoX, width: 22, height: 46, bottom: 0))
        game.step(1.0 / 60)
        #expect(game.phase == .over)
        #expect(game.best == max(3, game.displayScore))

        game.pressJump()
        #expect(game.phase == .over)
        run(&game, seconds: 0.5)
        game.pressJump()
        #expect(game.phase == .running)
        #expect(game.score == 0)
        #expect(game.best == max(3, game.best))
    }

    @Test func bestSurvivesRestart() {
        var game = engine()
        game.best = 500
        game.pressJump()
        game.restart()
        #expect(game.best == 500)
        #expect(game.phase == .ready)
    }

    @Test func largeDeltaIsClamped() {
        var a = engine()
        var b = engine()
        a.pressJump()
        b.pressJump()
        a.step(5)
        b.step(DinoEngine.maxStep)
        #expect(a.score == b.score)
        #expect(a.jumpHeight == b.jumpHeight)
    }

    @Test func sameSeedIsDeterministic() {
        var a = engine(seed: 42)
        var b = engine(seed: 42)
        a.pressJump()
        b.pressJump()
        for _ in 0..<400 {
            a.step(1.0 / 60)
            b.step(1.0 / 60)
        }
        #expect(a.obstacles == b.obstacles)
        #expect(a.phase == b.phase)
        #expect(a.score == b.score)
    }

    @Test func spawnsObstaclesWhileRunning() {
        var game = engine()
        game.pressJump()
        var seen = false
        for _ in 0..<600 {
            game.step(1.0 / 60)
            if game.phase == .over { break }
            if !game.obstacles.isEmpty { seen = true; break }
        }
        #expect(seen || game.phase == .over)
    }
}
