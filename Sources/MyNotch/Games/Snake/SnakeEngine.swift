protocol SnakeRandom: Sendable {
    mutating func next() -> UInt64
}

struct SnakeSplitMix64: SnakeRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum SnakeDirection: Equatable, Sendable {
    case up, down, left, right

    var opposite: SnakeDirection {
        switch self {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }
}

struct SnakePoint: Hashable, Sendable {
    var x: Int
    var y: Int

    func moved(_ direction: SnakeDirection) -> SnakePoint {
        switch direction {
        case .up: SnakePoint(x: x, y: y - 1)
        case .down: SnakePoint(x: x, y: y + 1)
        case .left: SnakePoint(x: x - 1, y: y)
        case .right: SnakePoint(x: x + 1, y: y)
        }
    }
}

struct SnakeEngine {
    enum Phase: Equatable, Sendable {
        case ready, running, paused, over
    }

    static let columns = 44
    static let rows = 10
    static let turnBufferSize = 2
    static let startBody = [SnakePoint(x: 10, y: 5), SnakePoint(x: 9, y: 5), SnakePoint(x: 8, y: 5)]

    private(set) var body: [SnakePoint]
    private(set) var direction: SnakeDirection
    private(set) var queuedTurns: [SnakeDirection] = []
    private(set) var food: SnakePoint?
    private(set) var phase: Phase = .ready
    private(set) var score = 0
    var best = 0
    private var random: any SnakeRandom

    init(
        random: any SnakeRandom,
        body: [SnakePoint] = SnakeEngine.startBody,
        direction: SnakeDirection = .right,
        food: SnakePoint? = nil
    ) {
        var generator = random
        let initialFood = food ?? Self.randomFreeCell(avoiding: body, using: &generator)
        self.random = generator
        self.body = body
        self.direction = direction
        self.food = initialFood
    }

    var stepInterval: Double { max(0.075, 0.15 - 0.0025 * Double(score)) }

    mutating func turn(_ next: SnakeDirection) {
        switch phase {
        case .ready:
            guard next != direction.opposite else { return }
            direction = next
            phase = .running
        case .running:
            let reference = queuedTurns.last ?? direction
            guard next != reference, next != reference.opposite, queuedTurns.count < Self.turnBufferSize else { return }
            queuedTurns.append(next)
        case .paused, .over:
            return
        }
    }

    mutating func togglePause() {
        switch phase {
        case .running: phase = .paused
        case .paused: phase = .running
        case .ready, .over: return
        }
    }

    mutating func pauseIfRunning() {
        if phase == .running { phase = .paused }
    }

    mutating func restart() {
        guard phase == .over else { return }
        var fresh = SnakeEngine(random: random)
        fresh.best = best
        self = fresh
    }

    mutating func step() {
        guard phase == .running else { return }
        if !queuedTurns.isEmpty {
            direction = queuedTurns.removeFirst()
        }

        let next = body[0].moved(direction)
        let eats = next == food
        let blocked = eats ? body.contains(next) : body.dropLast().contains(next)
        let inside = (0..<Self.columns).contains(next.x) && (0..<Self.rows).contains(next.y)
        guard inside, !blocked else {
            phase = .over
            return
        }

        body.insert(next, at: 0)
        if eats {
            score += 1
            best = max(best, score)
            food = Self.randomFreeCell(avoiding: body, using: &random)
            if food == nil { phase = .over }
        } else {
            body.removeLast()
        }
    }

    private static func randomFreeCell(avoiding body: [SnakePoint], using random: inout any SnakeRandom) -> SnakePoint? {
        let occupied = Set(body)
        let free = (0..<rows).flatMap { y in (0..<columns).map { SnakePoint(x: $0, y: y) } }
            .filter { !occupied.contains($0) }
        guard !free.isEmpty else { return nil }
        return free[Int(random.next() % UInt64(free.count))]
    }
}
