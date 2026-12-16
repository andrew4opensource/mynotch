import CoreGraphics

protocol DinoRandom: Sendable {
    mutating func next() -> Double
}

struct DinoSplitMix64: DinoRandom {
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

struct DinoObstacle: Equatable {
    enum Kind: Equatable {
        case cactus(count: Int, large: Bool)
        case pterodactyl
    }

    var kind: Kind
    var x: Double
    var width: Double
    var height: Double
    var bottom: Double
}

struct DinoCloud: Equatable {
    var x: Double
    var y: Double
    var scale: Double
}

struct DinoEngine {
    enum Phase: Equatable {
        case ready, running, over
    }

    static let worldHeight = 158.0
    static let groundY = 128.0
    static let dinoX = 56.0
    static let standSize = CGSize(width: 40, height: 44)
    static let duckSize = CGSize(width: 52, height: 28)
    static let gravity = 2400.0
    static let fastFallMultiplier = 3.2
    static let jumpVelocity = 640.0
    static let baseSpeed = 300.0
    static let maxSpeed = 640.0
    static let scorePerPixel = 0.035
    static let maxStep = 1.0 / 20.0
    static let restartDelay = 0.35
    static let nightInterval = 700.0
    static let pterodactylMinScore = 120.0

    var worldWidth: Double
    var random: any DinoRandom

    private(set) var phase: Phase = .ready
    private(set) var score = 0.0
    var best = 0
    private(set) var speed = DinoEngine.baseSpeed
    private(set) var jumpHeight = 0.0
    private(set) var verticalVelocity = 0.0
    private(set) var downHeld = false
    private(set) var obstacles: [DinoObstacle] = []
    private(set) var clouds: [DinoCloud] = []
    private(set) var scroll = 0.0
    private(set) var elapsed = 0.0
    private(set) var timeSinceOver = 0.0
    private(set) var nightAmount = 0.0
    private(set) var isNight = false
    private(set) var newBest = false
    private var distanceToSpawn = 420.0
    private var cloudTimer = 0.0

    init(worldWidth: Double = 920, random: any DinoRandom = DinoSplitMix64(seed: 1)) {
        self.worldWidth = worldWidth
        self.random = random
        seedClouds()
    }

    var isAirborne: Bool { jumpHeight > 0 || verticalVelocity > 0 }
    var isDucking: Bool { downHeld && !isAirborne && phase == .running }
    var displayScore: Int { Int(score) }
    var canRestart: Bool { phase == .over && timeSinceOver >= Self.restartDelay }

    var dinoSize: CGSize { isDucking ? Self.duckSize : Self.standSize }

    var dinoRect: CGRect {
        let size = dinoSize
        return CGRect(x: Self.dinoX, y: Self.groundY - jumpHeight - size.height, width: size.width, height: size.height)
    }

    var dinoHitbox: CGRect { dinoRect.insetBy(dx: 6, dy: 5) }

    func hitbox(of obstacle: DinoObstacle) -> CGRect {
        let rect = CGRect(
            x: obstacle.x,
            y: Self.groundY - obstacle.bottom - obstacle.height,
            width: obstacle.width,
            height: obstacle.height
        )
        switch obstacle.kind {
        case .cactus: return rect.insetBy(dx: 3, dy: 2)
        case .pterodactyl: return rect.insetBy(dx: 4, dy: 5)
        }
    }

    mutating func pressJump() {
        switch phase {
        case .ready:
            phase = .running
            startJump()
        case .running:
            if !isAirborne { startJump() }
        case .over:
            if canRestart { restart(startRunning: true) }
        }
    }

    mutating func releaseJump() {
        if verticalVelocity > Self.jumpVelocity * 0.45 {
            verticalVelocity = Self.jumpVelocity * 0.45
        }
    }

    mutating func setDown(_ held: Bool) {
        downHeld = held
    }

    mutating func restart(startRunning: Bool = false) {
        let keptBest = best
        let keptWidth = worldWidth
        self = DinoEngine(worldWidth: keptWidth, random: random)
        best = keptBest
        if startRunning { phase = .running }
    }

    private mutating func startJump() {
        verticalVelocity = Self.jumpVelocity
        jumpHeight = 0.001
    }

    mutating func step(_ rawDelta: Double) {
        let dt = min(max(rawDelta, 0), Self.maxStep)
        elapsed += dt
        updateClouds(dt)

        switch phase {
        case .ready:
            scroll += Self.baseSpeed * 0.35 * dt
        case .running:
            advance(dt)
        case .over:
            timeSinceOver += dt
        }
    }

    private mutating func advance(_ dt: Double) {
        speed = min(Self.maxSpeed, Self.baseSpeed + score * 0.25)
        scroll += speed * dt
        score += speed * dt * Self.scorePerPixel
        updateNight(dt)
        updateJump(dt)
        moveObstacles(dt)
        spawnIfNeeded(dt)

        if collides() { gameOver() }
    }

    private mutating func updateJump(_ dt: Double) {
        guard isAirborne else { return }
        let multiplier = downHeld && verticalVelocity < 0.5 * Self.jumpVelocity ? Self.fastFallMultiplier : 1
        verticalVelocity -= Self.gravity * multiplier * dt
        jumpHeight += verticalVelocity * dt
        if jumpHeight <= 0 {
            jumpHeight = 0
            verticalVelocity = 0
        }
    }

    private mutating func updateNight(_ dt: Double) {
        isNight = Int(score / Self.nightInterval) % 2 == 1
        let target = isNight ? 1.0 : 0.0
        let delta = 2.0 * dt
        if nightAmount < target { nightAmount = min(target, nightAmount + delta) }
        if nightAmount > target { nightAmount = max(target, nightAmount - delta) }
    }

    private mutating func moveObstacles(_ dt: Double) {
        for index in obstacles.indices {
            let extra = obstacles[index].kind == .pterodactyl ? 70.0 : 0
            obstacles[index].x -= (speed + extra) * dt
        }
        obstacles.removeAll { $0.x + $0.width < -20 }
    }

    private mutating func spawnIfNeeded(_ dt: Double) {
        distanceToSpawn -= speed * dt
        guard distanceToSpawn <= 0 else { return }
        let obstacle = makeObstacle()
        obstacles.append(obstacle)
        let minGap = speed * 0.62 + obstacle.width
        distanceToSpawn = minGap + random.next() * speed * 0.8
    }

    private mutating func makeObstacle() -> DinoObstacle {
        let x = worldWidth + 20
        if score >= Self.pterodactylMinScore, random.next() < 0.28 {
            let bottoms = [6.0, 30.0, 66.0]
            let bottom = bottoms[min(bottoms.count - 1, Int(random.next() * Double(bottoms.count)))]
            return DinoObstacle(kind: .pterodactyl, x: x, width: 40, height: 28, bottom: bottom)
        }
        let large = random.next() < 0.4
        let maxCount = large ? 2 : 3
        let count = 1 + min(maxCount - 1, Int(random.next() * Double(maxCount)))
        let unitWidth = large ? 22.0 : 16.0
        let height = large ? 46.0 : 32.0
        return DinoObstacle(
            kind: .cactus(count: count, large: large),
            x: x,
            width: unitWidth * Double(count) + Double(count - 1) * 2,
            height: height,
            bottom: 0
        )
    }

    private func collides() -> Bool {
        let dino = dinoHitbox
        return obstacles.contains { dino.intersects(hitbox(of: $0)) }
    }

    private mutating func gameOver() {
        phase = .over
        timeSinceOver = 0
        downHeld = false
        let final = displayScore
        if final > best {
            best = final
            newBest = true
        }
    }

    private mutating func seedClouds() {
        clouds = (0..<3).map { index in
            DinoCloud(
                x: worldWidth * (Double(index) + random.next() * 0.8) / 3,
                y: 14 + random.next() * 40,
                scale: 0.8 + random.next() * 0.5
            )
        }
    }

    private mutating func updateClouds(_ dt: Double) {
        let drift = (phase == .running ? speed : Self.baseSpeed * 0.35) * 0.18
        for index in clouds.indices { clouds[index].x -= drift * dt }
        clouds.removeAll { $0.x < -60 }
        cloudTimer -= dt
        if cloudTimer <= 0, clouds.count < 5 {
            clouds.append(DinoCloud(x: worldWidth + 20, y: 12 + random.next() * 44, scale: 0.8 + random.next() * 0.5))
            cloudTimer = 1.5 + random.next() * 3
        }
    }

    mutating func placeObstacle(_ obstacle: DinoObstacle) {
        obstacles.append(obstacle)
    }
}
