import Foundation

enum TetrisKind: Int, CaseIterable, Sendable {
    case i, o, t, s, z, j, l

    var boxSize: Int {
        switch self {
        case .i: 4
        case .o: 2
        default: 3
        }
    }

    private var standardCells: [(col: Int, row: Int)] {
        switch self {
        case .i: [(0, 1), (1, 1), (2, 1), (3, 1)]
        case .o: [(0, 0), (1, 0), (0, 1), (1, 1)]
        case .t: [(1, 0), (0, 1), (1, 1), (2, 1)]
        case .s: [(1, 0), (2, 0), (0, 1), (1, 1)]
        case .z: [(0, 0), (1, 0), (1, 1), (2, 1)]
        case .j: [(0, 0), (0, 1), (1, 1), (2, 1)]
        case .l: [(2, 0), (0, 1), (1, 1), (2, 1)]
        }
    }

    func cells(rotation: Int) -> [TetrisPoint] {
        let n = boxSize
        var cells = standardCells.map { TetrisPoint(x: $0.row, y: n - 1 - $0.col) }
        for _ in 0..<(((rotation % 4) + 4) % 4) {
            cells = cells.map { TetrisPoint(x: n - 1 - $0.y, y: $0.x) }
        }
        return cells
    }
}

struct TetrisPoint: Hashable, Sendable {
    var x: Int
    var y: Int
}

struct TetrisPiece: Equatable, Sendable {
    var kind: TetrisKind
    var rotation = 0
    var x: Int
    var y: Int

    var cells: [TetrisPoint] {
        kind.cells(rotation: rotation).map { TetrisPoint(x: $0.x + x, y: $0.y + y) }
    }
}

struct TetrisEngine {
    static let columns = 20
    static let rows = 10
    static let bagSize = TetrisKind.allCases.count

    private static let kicks: [TetrisPoint] = [
        (0, 0), (-1, 0), (1, 0), (-2, 0), (2, 0),
        (0, -1), (0, 1), (0, -2), (0, 2),
        (-1, -1), (-1, 1), (1, -1), (1, 1),
    ].map { TetrisPoint(x: $0.0, y: $0.1) }

    var board: [[TetrisKind?]] = Array(
        repeating: Array(repeating: nil, count: TetrisEngine.columns),
        count: TetrisEngine.rows
    )
    var current: TetrisPiece?
    var hold: TetrisKind?
    var canHold = true
    var score = 0
    var lines = 0
    var isGameOver = false
    private(set) var queue: [TetrisKind] = []
    private var gravityClock = 0.0
    private var rng: any RandomNumberGenerator

    var level: Int { lines / 10 + 1 }

    init(rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.rng = rng
        refillQueue()
        spawn(drawNext())
    }

    static func gravityInterval(level: Int) -> Double {
        let l = Double(max(level, 1) - 1)
        return max(0.04, pow(0.8 - l * 0.007, l))
    }

    static func lineScore(_ cleared: Int) -> Int {
        switch cleared {
        case 1: 100
        case 2: 300
        case 3: 500
        case 4: 800
        default: 0
        }
    }

    func upcoming(_ count: Int) -> [TetrisKind] {
        Array(queue.prefix(count))
    }

    func fits(_ piece: TetrisPiece) -> Bool {
        piece.cells.allSatisfy {
            $0.x >= 0 && $0.x < Self.columns && $0.y >= 0 && $0.y < Self.rows && board[$0.y][$0.x] == nil
        }
    }

    var ghost: TetrisPiece? {
        guard var piece = current else { return nil }
        while true {
            var next = piece
            next.x += 1
            guard fits(next) else { return piece }
            piece = next
        }
    }

    @discardableResult
    mutating func move(dx: Int, dy: Int) -> Bool {
        guard !isGameOver, var piece = current else { return false }
        piece.x += dx
        piece.y += dy
        guard fits(piece) else { return false }
        current = piece
        return true
    }

    @discardableResult
    mutating func shift(_ dy: Int) -> Bool {
        move(dx: 0, dy: dy)
    }

    @discardableResult
    mutating func rotate(clockwise: Bool) -> Bool {
        guard !isGameOver, var piece = current, piece.kind != .o else { return false }
        piece.rotation = (piece.rotation + (clockwise ? 1 : 3)) % 4
        let origin = piece
        for kick in Self.kicks {
            piece.x = origin.x + kick.x
            piece.y = origin.y + kick.y
            if fits(piece) {
                current = piece
                return true
            }
        }
        return false
    }

    @discardableResult
    mutating func softDrop() -> Bool {
        guard !isGameOver, current != nil else { return false }
        if move(dx: 1, dy: 0) {
            score += 1
            return true
        }
        lock()
        return false
    }

    mutating func hardDrop() {
        guard !isGameOver, let target = ghost, let piece = current else { return }
        score += 2 * (target.x - piece.x)
        current = target
        lock()
    }

    mutating func holdPiece() {
        guard !isGameOver, canHold, let piece = current else { return }
        canHold = false
        if let held = hold {
            hold = piece.kind
            spawn(held)
        } else {
            hold = piece.kind
            spawn(drawNext())
        }
    }

    mutating func advance(by dt: Double) {
        guard !isGameOver else { return }
        gravityClock += dt
        let interval = Self.gravityInterval(level: level)
        var steps = 0
        while gravityClock >= interval, steps < 8, !isGameOver {
            gravityClock -= interval
            steps += 1
            if !move(dx: 1, dy: 0) { lock() }
        }
        if steps == 8 { gravityClock = 0 }
    }

    mutating func lock() {
        guard let piece = current else { return }
        for cell in piece.cells where cell.y >= 0 && cell.y < Self.rows && cell.x >= 0 && cell.x < Self.columns {
            board[cell.y][cell.x] = piece.kind
        }
        current = nil
        let cleared = clearColumns()
        score += Self.lineScore(cleared) * level
        lines += cleared
        canHold = true
        gravityClock = 0
        spawn(drawNext())
    }

    @discardableResult
    mutating func clearColumns() -> Int {
        let full = Set((0..<Self.columns).filter { x in (0..<Self.rows).allSatisfy { board[$0][x] != nil } })
        guard !full.isEmpty else { return 0 }
        for y in 0..<Self.rows {
            let kept = (0..<Self.columns).filter { !full.contains($0) }.map { board[y][$0] }
            board[y] = Array(repeating: nil, count: full.count) + kept
        }
        return full.count
    }

    private mutating func spawn(_ kind: TetrisKind) {
        let piece = TetrisPiece(kind: kind, x: 0, y: (Self.rows - kind.boxSize) / 2)
        if fits(piece) {
            current = piece
        } else {
            current = piece
            isGameOver = true
        }
    }

    private mutating func drawNext() -> TetrisKind {
        let kind = queue.removeFirst()
        refillQueue()
        return kind
    }

    private mutating func refillQueue() {
        while queue.count < Self.bagSize * 2 {
            var bag = TetrisKind.allCases
            bag.shuffle(using: &rng)
            queue.append(contentsOf: bag)
        }
    }
}
