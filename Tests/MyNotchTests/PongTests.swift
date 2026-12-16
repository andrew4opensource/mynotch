import Testing
@testable import MyNotch

struct PongEngineTests {
    private func playingEngine(seed: UInt64 = 11) -> PongEngine {
        var game = PongEngine(worldWidth: 920, random: PongSplitMix64(seed: seed))
        game.primaryAction()
        return game
    }

    private func score(_ scorer: PongSide, in game: inout PongEngine) {
        game.primaryAction()
        switch scorer {
        case .cpu: game.ball = PongBall(x: 1, y: 40, vx: -600, vy: 0)
        case .player: game.ball = PongBall(x: 919, y: 40, vx: 600, vy: 0)
        }
        game.step(1.0 / 30)
    }

    @Test func ballBouncesOffTopWall() {
        var game = playingEngine()
        game.ball = PongBall(x: 460, y: 1, vx: 0, vy: -100)
        game.step(1.0 / 30)
        #expect(game.ball.vy > 0)
        #expect(game.ball.y >= PongEngine.ballHalf)
    }

    @Test func ballBouncesOffBottomWall() {
        var game = playingEngine()
        game.ball = PongBall(x: 460, y: PongEngine.worldHeight - 1, vx: 0, vy: 100)
        game.step(1.0 / 30)
        #expect(game.ball.vy < 0)
        #expect(game.ball.y <= PongEngine.worldHeight - PongEngine.ballHalf)
    }

    @Test func paddleHitAngleFollowsContactPoint() {
        var low = playingEngine()
        low.playerY = 79
        low.ball = PongBall(x: 26, y: 79 + 12, vx: -200, vy: 0)
        low.step(1.0 / 30)
        #expect(low.ball.vx > 0)
        #expect(low.ball.vy > 0)

        var high = playingEngine()
        high.playerY = 79
        high.ball = PongBall(x: 26, y: 79 - 14, vx: -200, vy: 0)
        high.step(1.0 / 30)
        #expect(high.ball.vx > 0)
        #expect(high.ball.vy < 0)

        var centre = playingEngine()
        centre.playerY = 79
        centre.ball = PongBall(x: 26, y: 79, vx: -200, vy: 0)
        centre.step(1.0 / 30)
        #expect(abs(centre.ball.vy) < 1e-9)
    }

    @Test func paddleHitSpeedsBallUp() {
        var game = playingEngine()
        game.playerY = 79
        game.ball = PongBall(x: 26, y: 79, vx: -170, vy: 0)
        let before = game.ballSpeed
        game.step(1.0 / 30)
        #expect(game.ballSpeed == before + PongEngine.speedGainPerHit)
        let magnitude = (game.ball.vx * game.ball.vx + game.ball.vy * game.ball.vy).squareRoot()
        #expect(abs(magnitude - game.ballSpeed) < 1e-6)
    }

    @Test func ballSpeedNeverExceedsCap() {
        var game = playingEngine()
        for _ in 0..<200 {
            game.playerY = 79
            game.cpuY = 79
            game.ball = PongBall(x: 26, y: 79, vx: -400, vy: 0)
            game.step(1.0 / 30)
        }
        #expect(game.ballSpeed == PongEngine.maxBallSpeed)
    }

    @Test func pointResetsBallAndServesTowardConcedingSide() {
        var game = playingEngine()
        game.ball = PongBall(x: 1, y: 40, vx: -600, vy: 0)
        game.step(1.0 / 30)
        #expect(game.cpuScore == 1)
        #expect(game.playerScore == 0)
        #expect(game.phase == .ready)
        #expect(game.ball.x == 460)
        #expect(game.ball.y == PongEngine.worldHeight / 2)
        #expect(game.ball.vx == 0 && game.ball.vy == 0)
        #expect(game.ballSpeed == PongEngine.initialBallSpeed)

        game.primaryAction()
        #expect(game.phase == .playing)
        #expect(game.ball.vx < 0)
    }

    @Test func matchEndsAtSevenPoints() {
        var game = PongEngine(random: PongSplitMix64(seed: 5))
        for _ in 0..<6 { score(.cpu, in: &game) }
        #expect(game.cpuScore == 6)
        #expect(game.phase == .ready)

        score(.cpu, in: &game)
        #expect(game.cpuScore == 7)
        #expect(game.phase == .matchOver)
        #expect(game.matchWinner == .cpu)
        #expect(game.wins == 0)
        #expect(game.winStreak == 0)

        game.primaryAction()
        #expect(game.phase == .matchOver)

        game.restartMatch()
        #expect(game.phase == .ready)
        #expect(game.playerScore == 0 && game.cpuScore == 0)
    }

    @Test func playerMatchWinIncrementsStreakAndRaisesDifficulty() {
        var game = PongEngine(random: PongSplitMix64(seed: 9))
        let baseSpeed = game.cpuMaxSpeed
        for _ in 0..<7 { score(.player, in: &game) }
        #expect(game.matchWinner == .player)
        #expect(game.wins == 1)
        #expect(game.winStreak == 1)
        #expect(game.bestStreak == 1)
        #expect(game.cpuMaxSpeed > baseSpeed)
    }

    @Test func cpuPaddleNeverExceedsSpeedCap() {
        var game = playingEngine()
        game.cpuY = 6
        let dt = 1.0 / 60
        let cap = game.cpuMaxSpeed * dt + 1e-9
        var previous = game.cpuY
        for _ in 0..<240 {
            game.ball = PongBall(x: 300, y: 150, vx: 100, vy: 0)
            game.step(dt)
            #expect(abs(game.cpuY - previous) <= cap)
            previous = game.cpuY
        }
        #expect(game.cpuY > 100)
    }
}
