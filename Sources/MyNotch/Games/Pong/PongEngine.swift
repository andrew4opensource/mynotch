import CoreGraphics
import Foundation

struct PongSplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    mutating func signed(_ magnitude: Double) -> Double {
        (next() * 2 - 1) * magnitude
    }
}

enum PongSide: Equatable {
    case player, cpu

    var opponent: PongSide { self == .player ? .cpu : .player }
}

enum PongPhase: Equatable {
    case ready, playing, paused, matchOver
}

struct PongBall: Equatable {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
}

struct PongEngine {
    static let worldHeight = 158.0
    static let defaultWidth = 920.0
    static let winningScore = 7
    static let paddleWidth = 6.0
    static let paddleHeight = 34.0
    static let paddleInset = 16.0
    static let ballHalf = 2.5
    static let maxStep = 1.0 / 30.0
    static let maxSubstepDistance = 2.0
    static let initialBallSpeed = 170.0
    static let speedGainPerHit = 9.0
    static let maxBallSpeed = 400.0
    static let maxBounceAngle = 0.95
    static let serveSpread = 0.35
    static let playerKeySpeed = 230.0
    static let playerPointerSpeed = 900.0
    static let maxDifficultyStreak = 6.0

    var worldWidth: Double
    var random: PongSplitMix64
    var ball: PongBall
    var playerY: Double
    var cpuY: Double

    private(set) var phase: PongPhase = .ready
    private(set) var playerScore = 0
    private(set) var cpuScore = 0
    private(set) var ballSpeed = PongEngine.initialBallSpeed
    private(set) var serveTarget: PongSide = .cpu
    private(set) var matchWinner: PongSide?
    private(set) var wins: Int
    private(set) var winStreak = 0
    private(set) var bestStreak: Int
    private(set) var movingUp = false
    private(set) var movingDown = false
    private(set) var pointerY: Double?
    private var cpuAimY: Double
    private var cpuReactionTimer = 0.0

    init(
        worldWidth: Double = PongEngine.defaultWidth,
        random: PongSplitMix64 = PongSplitMix64(seed: 1),
        wins: Int = 0,
        bestStreak: Int = 0
    ) {
        self.worldWidth = worldWidth
        self.random = random
        self.wins = wins
        self.bestStreak = bestStreak
        ball = PongBall(x: worldWidth / 2, y: Self.worldHeight / 2, vx: 0, vy: 0)
        playerY = Self.worldHeight / 2
        cpuY = Self.worldHeight / 2
        cpuAimY = Self.worldHeight / 2
    }

    var difficulty: Double { min(1, Double(winStreak) / Self.maxDifficultyStreak) }
    var cpuMaxSpeed: Double { 110 + 130 * difficulty }
    var cpuReactionInterval: Double { 0.22 - 0.12 * difficulty }
    var cpuAimError: Double { 22 - 16 * difficulty }

    func paddleLeft(_ side: PongSide) -> Double {
        switch side {
        case .player: Self.paddleInset
        case .cpu: worldWidth - Self.paddleInset - Self.paddleWidth
        }
    }

    func paddleY(_ side: PongSide) -> Double {
        side == .player ? playerY : cpuY
    }

    mutating func setMovement(up: Bool, down: Bool) {
        movingUp = up
        movingDown = down
    }

    mutating func setPointer(_ y: Double?) {
        pointerY = y
    }

    mutating func primaryAction() {
        switch phase {
        case .ready: serve()
        case .playing: phase = .paused
        case .paused: phase = .playing
        case .matchOver: break
        }
    }

    mutating func pause() {
        if phase == .playing { phase = .paused }
    }

    mutating func restartMatch() {
        guard phase == .matchOver else { return }
        playerScore = 0
        cpuScore = 0
        matchWinner = nil
        phase = .ready
        resetBall()
    }

    mutating func step(_ rawDelta: Double) {
        let dt = min(max(rawDelta, 0), Self.maxStep)
        switch phase {
        case .ready:
            movePlayer(dt)
            moveCPU(dt)
        case .playing:
            movePlayer(dt)
            moveCPU(dt)
            advanceBall(dt)
        case .paused, .matchOver:
            break
        }
    }

    private mutating func serve() {
        phase = .playing
        let direction: Double = serveTarget == .player ? -1 : 1
        let angle = random.signed(Self.serveSpread)
        ball.vx = direction * ballSpeed * cos(angle)
        ball.vy = ballSpeed * sin(angle)
    }

    private mutating func resetBall() {
        ball = PongBall(x: worldWidth / 2, y: Self.worldHeight / 2, vx: 0, vy: 0)
        ballSpeed = Self.initialBallSpeed
    }

    private func clampPaddle(_ y: Double) -> Double {
        min(max(y, Self.paddleHeight / 2), Self.worldHeight - Self.paddleHeight / 2)
    }

    private mutating func movePlayer(_ dt: Double) {
        let direction = (movingDown ? 1.0 : 0) - (movingUp ? 1.0 : 0)
        if direction != 0 {
            playerY += direction * Self.playerKeySpeed * dt
        } else if let pointerY {
            let limit = Self.playerPointerSpeed * dt
            playerY += min(max(pointerY - playerY, -limit), limit)
        }
        playerY = clampPaddle(playerY)
    }

    private mutating func moveCPU(_ dt: Double) {
        cpuReactionTimer -= dt
        if cpuReactionTimer <= 0 {
            cpuReactionTimer = cpuReactionInterval
            cpuAimY = ball.vx > 0 ? ball.y + random.signed(cpuAimError) : Self.worldHeight / 2
        }
        let limit = cpuMaxSpeed * dt
        cpuY = clampPaddle(cpuY + min(max(cpuAimY - cpuY, -limit), limit))
    }

    private mutating func advanceBall(_ dt: Double) {
        let travel = hypot(ball.vx, ball.vy) * dt
        let substeps = max(1, Int((travel / Self.maxSubstepDistance).rounded(.up)))
        let h = dt / Double(substeps)
        for _ in 0..<substeps {
            ball.x += ball.vx * h
            ball.y += ball.vy * h
            reflectOffWalls()
            if ball.vx < 0, overlapsPaddle(.player) {
                deflect(from: .player)
            } else if ball.vx > 0, overlapsPaddle(.cpu) {
                deflect(from: .cpu)
            }
            if ball.x + Self.ballHalf < 0 {
                scorePoint(for: .cpu)
                return
            }
            if ball.x - Self.ballHalf > worldWidth {
                scorePoint(for: .player)
                return
            }
        }
    }

    private mutating func reflectOffWalls() {
        if ball.y - Self.ballHalf < 0 {
            ball.y = Self.ballHalf
            ball.vy = abs(ball.vy)
        }
        if ball.y + Self.ballHalf > Self.worldHeight {
            ball.y = Self.worldHeight - Self.ballHalf
            ball.vy = -abs(ball.vy)
        }
    }

    private func overlapsPaddle(_ side: PongSide) -> Bool {
        let left = paddleLeft(side)
        let horizontal = ball.x + Self.ballHalf >= left && ball.x - Self.ballHalf <= left + Self.paddleWidth
        let vertical = abs(ball.y - paddleY(side)) <= Self.paddleHeight / 2 + Self.ballHalf
        return horizontal && vertical
    }

    private mutating func deflect(from side: PongSide) {
        let offset = min(1, max(-1, (ball.y - paddleY(side)) / (Self.paddleHeight / 2)))
        let angle = offset * Self.maxBounceAngle
        ballSpeed = min(Self.maxBallSpeed, ballSpeed + Self.speedGainPerHit)
        switch side {
        case .player:
            ball.x = paddleLeft(.player) + Self.paddleWidth + Self.ballHalf
            ball.vx = ballSpeed * cos(angle)
        case .cpu:
            ball.x = paddleLeft(.cpu) - Self.ballHalf
            ball.vx = -ballSpeed * cos(angle)
        }
        ball.vy = ballSpeed * sin(angle)
    }

    private mutating func scorePoint(for scorer: PongSide) {
        switch scorer {
        case .player: playerScore += 1
        case .cpu: cpuScore += 1
        }
        serveTarget = scorer.opponent
        if playerScore >= Self.winningScore || cpuScore >= Self.winningScore {
            endMatch(winner: scorer)
        } else {
            phase = .ready
            resetBall()
        }
    }

    private mutating func endMatch(winner: PongSide) {
        phase = .matchOver
        matchWinner = winner
        resetBall()
        if winner == .player {
            wins += 1
            winStreak += 1
            bestStreak = max(bestStreak, winStreak)
        } else {
            winStreak = 0
        }
    }
}
