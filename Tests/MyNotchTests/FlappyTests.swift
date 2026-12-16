import Testing
@testable import MyNotch

struct FlappyEngineTests {
    private func engine(seed: UInt64 = 7) -> FlappyEngine {
        FlappyEngine(worldWidth: 920, random: FlappySplitMix64(seed: seed))
    }

    private func run(_ game: inout FlappyEngine, seconds: Double, dt: Double = 1.0 / 60) {
        var t = 0.0
        while t < seconds {
            game.step(dt)
            t += dt
        }
    }

    @Test func startsReadyAndFlapStartsRun() {
        var game = engine()
        #expect(game.phase == .ready)
        game.pressFlap()
        #expect(game.phase == .running)
        #expect(game.velocity == -FlappyEngine.flapVelocity)
    }

    @Test func flapImpulseRisesToExpectedApexThenGravityReturnsIt() {
        var game = engine()
        game.pressFlap()
        let start = game.birdY
        var apex = start
        var frames = 0
        while game.velocity < 0, frames < 600 {
            game.step(1.0 / 120)
            apex = min(apex, game.birdY)
            frames += 1
        }
        let expectedRise = FlappyEngine.flapVelocity * FlappyEngine.flapVelocity / (2 * FlappyEngine.gravity)
        #expect(abs((start - apex) - expectedRise) < 1.5)
        #expect(game.velocity >= 0)
    }

    @Test func flappingWhileFallingRaisesBird() {
        var game = engine()
        game.pressFlap()
        run(&game, seconds: 0.6)
        let before = game.birdY
        game.pressFlap()
        game.step(1.0 / 60)
        #expect(game.birdY < before)
    }

    @Test func fallingIntoFloorEndsGame() {
        var game = engine()
        game.pressFlap()
        run(&game, seconds: 3)
        #expect(game.phase == .over)
        #expect(game.birdRect.maxY <= FlappyEngine.floorY + 0.001)
    }

    @Test func flappingIntoCeilingEndsGame() {
        var game = engine()
        game.pressFlap()
        var frames = 0
        while game.phase == .running, frames < 300 {
            game.pressFlap()
            game.step(1.0 / 60)
            frames += 1
        }
        #expect(game.phase == .over)
        #expect(game.birdRect.minY >= -0.001)
    }

    @Test func spawnedPipeGapsStayWithinPlayArea() {
        var game = engine(seed: 99)
        let range = FlappyEngine.gapTopRange
        var gaps: Set<Double> = []
        game.pressFlap()
        for _ in 0..<20000 {
            if game.phase == .over { game.restart(startRunning: true) }
            if game.phase == .running, game.birdY > 80 { game.pressFlap() }
            game.step(1.0 / 60)
            for pipe in game.pipes {
                gaps.insert(pipe.gapTop)
            }
        }
        #expect(gaps.count > 10)
        #expect(gaps.allSatisfy { range.contains($0) })
        #expect(gaps.allSatisfy { $0 + FlappyEngine.gap <= FlappyEngine.floorY })
    }

    @Test func firstPipeAppearsAfterFirstPipeDistance() {
        var game = engine()
        game.pressFlap()
        var frames = 0
        while game.pipes.isEmpty, frames < 1200 {
            if game.birdY > 80 { game.pressFlap() }
            game.step(1.0 / 60)
            frames += 1
        }
        #expect(!game.pipes.isEmpty)
        #expect(game.pipes.first.map { $0.x > game.worldWidth - 20 } ?? false)
    }

    @Test func passingPipeScoresOncePerPipe() {
        var game = engine()
        game.pressFlap()
        let x = game.birdX
        game.placePipe(FlappyPipe(x: x - FlappyEngine.birdSize.width / 2 - FlappyEngine.pipeWidth - 2, gapTop: 40))
        game.step(1.0 / 60)
        #expect(game.score == 1)
        game.step(1.0 / 60)
        #expect(game.score == 1)
        #expect(game.phase == .running)
        #expect(game.speed == FlappyEngine.baseSpeed + FlappyEngine.speedPerPipe)
    }

    @Test func pipeOverlappingBirdEndsGame() {
        var game = engine()
        game.pressFlap()
        game.placePipe(FlappyPipe(x: game.birdX - 13, gapTop: 0))
        game.step(1.0 / 60)
        #expect(game.phase == .over)
    }

    @Test func birdInsideGapSurvives() {
        var game = engine()
        game.pressFlap()
        game.placePipe(FlappyPipe(x: game.birdX - 13, gapTop: 40))
        game.step(1.0 / 60)
        #expect(game.phase == .running)
    }

    @Test func gameOverRecordsScoreAsBest() {
        var game = engine()
        game.pressFlap()
        let x = game.birdX
        game.placePipe(FlappyPipe(x: x - 37, gapTop: 40))
        game.placePipe(FlappyPipe(x: x - 13, gapTop: 0))
        game.step(1.0 / 60)
        #expect(game.phase == .over)
        #expect(game.best == 1)
        #expect(game.newBest)
    }

    @Test func restartWaitsForDelayThenResetsAndKeepsBest() {
        var game = engine()
        game.best = 3
        game.pressFlap()
        game.placePipe(FlappyPipe(x: game.birdX - 13, gapTop: 0))
        game.step(1.0 / 60)
        #expect(game.phase == .over)

        game.pressFlap()
        #expect(game.phase == .over)

        run(&game, seconds: FlappyEngine.restartDelay + 0.1)
        game.pressFlap()
        #expect(game.phase == .running)
        #expect(game.score == 0)
        #expect(game.pipes.isEmpty)
        #expect(game.best == 3)
    }

    @Test func largeDeltaIsClamped() {
        var a = engine()
        var b = engine()
        a.pressFlap()
        b.pressFlap()
        a.step(5)
        b.step(FlappyEngine.maxStep)
        #expect(a.birdY == b.birdY)
        #expect(a.elapsed == b.elapsed)
    }

    @Test func sameSeedProducesSameRun() {
        var a = engine(seed: 42)
        var b = engine(seed: 42)
        a.pressFlap()
        b.pressFlap()
        for frame in 0..<600 {
            if frame % 25 == 0 {
                a.pressFlap()
                b.pressFlap()
            }
            a.step(1.0 / 60)
            b.step(1.0 / 60)
        }
        #expect(a.pipes == b.pipes)
        #expect(a.phase == b.phase)
        #expect(a.score == b.score)
    }

    @Test func splitMixStaysInUnitIntervalAndRepeatsForSeed() {
        var a = FlappySplitMix64(seed: 5)
        var b = FlappySplitMix64(seed: 5)
        for _ in 0..<1000 {
            let value = a.next()
            #expect(value >= 0 && value < 1)
            #expect(value == b.next())
        }
    }
}
