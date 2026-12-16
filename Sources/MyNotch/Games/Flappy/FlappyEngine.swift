import CoreGraphics
import Foundation

protocol FlappyRandom: Sendable {
    mutating func next() -> Double
}

struct FlappySplitMix64: FlappyRandom {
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
}

struct FlappyPipe: Equatable {
    var x: Double
    var gapTop: Double
    var scored = false
}

struct FlappyEngine {
    enum Phase: Equatable {
        case ready, running, over
    }

    static let worldHeight = 158.0
    static let groundHeight = 14.0
    static let floorY = FlappyEngine.worldHeight - FlappyEngine.groundHeight
    static let restY = FlappyEngine.floorY / 2
    static let birdSize = CGSize(width: 18, height: 13)
    static let birdXFraction = 0.25
    static let gravity = 700.0
    static let flapVelocity = 230.0
    static let maxFallSpeed = 380.0
    static let baseSpeed = 110.0
    static let speedPerPipe = 3.0
    static let maxSpeed = 180.0
    static let pipeWidth = 26.0
    static let pipeCapHeight = 8.0
    static let pipeCapOverhang = 3.0
    static let gap = 58.0
    static let gapEdgeMargin = 14.0
    static let pipeSpacing = 170.0
    static let firstPipeDistance = 150.0
    static let maxStep = 1.0 / 20.0
    static let restartDelay = 0.6
    static let defaultWorldWidth = 920.0

    static var gapTopRange: ClosedRange<Double> {
        Self.gapEdgeMargin...(Self.floorY - Self.gapEdgeMargin - Self.gap)
    }

    static func rects(for pipe: FlappyPipe) -> (top: CGRect, bottom: CGRect) {
        let top = CGRect(x: pipe.x, y: 0, width: Self.pipeWidth, height: pipe.gapTop)
        let bottomY = pipe.gapTop + Self.gap
        let bottom = CGRect(x: pipe.x, y: bottomY, width: Self.pipeWidth, height: max(0, Self.floorY - bottomY))
        return (top, bottom)
    }

    var worldWidth: Double
    var random: any FlappyRandom

    private(set) var phase: Phase = .ready
    private(set) var score = 0
    var best = 0
    private(set) var birdY = FlappyEngine.restY
    private(set) var velocity = 0.0
    private(set) var pipes: [FlappyPipe] = []
    private(set) var speed = FlappyEngine.baseSpeed
    private(set) var scroll = 0.0
    private(set) var elapsed = 0.0
    private(set) var timeSinceOver = 0.0
    private(set) var newBest = false
    private var distanceToSpawn = FlappyEngine.firstPipeDistance

    init(worldWidth: Double = FlappyEngine.defaultWorldWidth, random: any FlappyRandom = FlappySplitMix64(seed: 1)) {
        self.worldWidth = worldWidth
        self.random = random
    }

    var birdX: Double { worldWidth * Self.birdXFraction }

    var birdRect: CGRect {
        CGRect(
            x: birdX - Self.birdSize.width / 2,
            y: birdY - Self.birdSize.height / 2,
            width: Self.birdSize.width,
            height: Self.birdSize.height
        )
    }

    var birdHitbox: CGRect { birdRect.insetBy(dx: 3, dy: 2) }

    var canRestart: Bool { phase == .over && timeSinceOver >= Self.restartDelay }

    mutating func pressFlap() {
        switch phase {
        case .ready:
            phase = .running
            flap()
        case .running:
            flap()
        case .over:
            if canRestart {
                restart(startRunning: true)
                flap()
            }
        }
    }

    mutating func restart(startRunning: Bool = false) {
        let keptBest = best
        let keptWidth = worldWidth
        self = FlappyEngine(worldWidth: keptWidth, random: random)
        best = keptBest
        if startRunning { phase = .running }
    }

    mutating func step(_ rawDelta: Double) {
        let dt = min(max(rawDelta, 0), Self.maxStep)
        elapsed += dt
        switch phase {
        case .ready:
            birdY = Self.restY + sin(elapsed * 4) * 4
            scroll += Self.baseSpeed * dt
        case .running:
            advance(dt)
        case .over:
            timeSinceOver += dt
        }
    }

    mutating func placePipe(_ pipe: FlappyPipe) {
        pipes.append(pipe)
    }

    private mutating func flap() {
        velocity = -Self.flapVelocity
    }

    private mutating func advance(_ dt: Double) {
        speed = min(Self.maxSpeed, Self.baseSpeed + Double(score) * Self.speedPerPipe)
        scroll += speed * dt
        movePipes(dt)
        spawnIfNeeded(dt)
        velocity = min(velocity + Self.gravity * dt, Self.maxFallSpeed)
        birdY += velocity * dt
        scorePipes()
        if collides() { gameOver() }
    }

    private mutating func movePipes(_ dt: Double) {
        for index in pipes.indices { pipes[index].x -= speed * dt }
        pipes.removeAll { $0.x + Self.pipeWidth < -10 }
    }

    private mutating func spawnIfNeeded(_ dt: Double) {
        distanceToSpawn -= speed * dt
        guard distanceToSpawn <= 0 else { return }
        let range = Self.gapTopRange
        let gapTop = range.lowerBound + random.next() * (range.upperBound - range.lowerBound)
        pipes.append(FlappyPipe(x: worldWidth + 10, gapTop: gapTop))
        distanceToSpawn += Self.pipeSpacing
    }

    private mutating func scorePipes() {
        let trailingEdge = birdX - Self.birdSize.width / 2
        for index in pipes.indices where !pipes[index].scored && pipes[index].x + Self.pipeWidth < trailingEdge {
            pipes[index].scored = true
            score += 1
        }
    }

    private func collides() -> Bool {
        let bird = birdRect
        if bird.minY <= 0 || bird.maxY >= Self.floorY { return true }
        let hitbox = birdHitbox
        return pipes.contains { pipe in
            let rects = Self.rects(for: pipe)
            return hitbox.intersects(rects.top) || hitbox.intersects(rects.bottom)
        }
    }

    private mutating func gameOver() {
        phase = .over
        timeSinceOver = 0
        velocity = 0
        let half = Self.birdSize.height / 2
        birdY = min(max(birdY, half), Self.floorY - half)
        if score > best {
            best = score
            newBest = true
        }
    }
}
