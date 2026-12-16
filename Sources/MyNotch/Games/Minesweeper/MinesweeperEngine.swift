import Foundation

struct MinesweeperSplitMix64: RandomNumberGenerator, Sendable {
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

enum MinesweeperDifficulty: String, CaseIterable, Identifiable, Sendable {
    case easy, medium, hard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .easy: "Easy"
        case .medium: "Medium"
        case .hard: "Hard"
        }
    }

    var columns: Int {
        switch self {
        case .easy: 20
        case .medium: 30
        case .hard: 40
        }
    }

    var rows: Int { 8 }

    var mineCount: Int {
        switch self {
        case .easy: 16
        case .medium: 36
        case .hard: 60
        }
    }
}

enum MinesweeperCellState: Equatable, Sendable {
    case hidden, flagged, revealed
}

enum MinesweeperStatus: Equatable, Sendable {
    case ready, playing, won, lost
}

struct MinesweeperCell: Equatable, Sendable {
    var hasMine = false
    var adjacentMines = 0
    var state: MinesweeperCellState = .hidden
}

struct MinesweeperEngine {
    let difficulty: MinesweeperDifficulty
    private(set) var cells: [MinesweeperCell]
    private(set) var status: MinesweeperStatus = .ready
    private(set) var explodedIndex: Int?
    private(set) var revealedCount = 0
    private var minesPlaced = false
    private var random: MinesweeperSplitMix64

    init(difficulty: MinesweeperDifficulty, random: MinesweeperSplitMix64) {
        self.difficulty = difficulty
        self.random = random
        cells = Array(repeating: MinesweeperCell(), count: difficulty.columns * difficulty.rows)
    }

    var columns: Int { difficulty.columns }
    var rows: Int { difficulty.rows }
    var mineCount: Int { difficulty.mineCount }
    var flagCount: Int { cells.reduce(0) { $0 + ($1.state == .flagged ? 1 : 0) } }
    var minesLeft: Int { mineCount - flagCount }
    var isOver: Bool { status == .won || status == .lost }

    func cellIndex(column: Int, row: Int) -> Int {
        row * columns + column
    }

    func coordinates(of index: Int) -> (column: Int, row: Int) {
        (index % columns, index / columns)
    }

    func neighbors(of index: Int) -> [Int] {
        let (column, row) = coordinates(of: index)
        var result: [Int] = []
        for dRow in -1...1 {
            for dColumn in -1...1 where dRow != 0 || dColumn != 0 {
                let neighborColumn = column + dColumn
                let neighborRow = row + dRow
                guard (0..<columns).contains(neighborColumn), (0..<rows).contains(neighborRow) else { continue }
                result.append(cellIndex(column: neighborColumn, row: neighborRow))
            }
        }
        return result
    }

    func isWrongFlag(_ index: Int) -> Bool {
        status == .lost && cells[index].state == .flagged && !cells[index].hasMine
    }

    mutating func reveal(_ index: Int) {
        guard !isOver, cells[index].state == .hidden else { return }
        if !minesPlaced {
            placeMines(avoiding: index)
            status = .playing
        }
        guard !cells[index].hasMine else {
            lose(at: index)
            return
        }
        floodReveal(from: index)
        checkWin()
    }

    mutating func chord(_ index: Int) {
        guard !isOver, cells[index].state == .revealed, cells[index].adjacentMines > 0 else { return }
        let adjacent = neighbors(of: index)
        let flagged = adjacent.filter { cells[$0].state == .flagged }.count
        guard flagged == cells[index].adjacentMines else { return }
        for neighbor in adjacent where cells[neighbor].state == .hidden {
            reveal(neighbor)
        }
    }

    mutating func toggleFlag(_ index: Int) {
        guard !isOver else { return }
        switch cells[index].state {
        case .hidden: cells[index].state = .flagged
        case .flagged: cells[index].state = .hidden
        case .revealed: break
        }
    }

    private mutating func placeMines(avoiding index: Int) {
        minesPlaced = true
        let safeZone = Set(neighbors(of: index) + [index])
        var candidates = cells.indices.filter { !safeZone.contains($0) }
        candidates.shuffle(using: &random)
        for mine in candidates.prefix(mineCount) {
            cells[mine].hasMine = true
        }
        let counts = cells.indices.map { cell in
            neighbors(of: cell).filter { cells[$0].hasMine }.count
        }
        for cell in cells.indices {
            cells[cell].adjacentMines = counts[cell]
        }
    }

    private mutating func floodReveal(from start: Int) {
        var pending = [start]
        while let index = pending.popLast() {
            guard cells[index].state == .hidden, !cells[index].hasMine else { continue }
            cells[index].state = .revealed
            revealedCount += 1
            if cells[index].adjacentMines == 0 {
                pending.append(contentsOf: neighbors(of: index))
            }
        }
    }

    private mutating func lose(at index: Int) {
        status = .lost
        explodedIndex = index
        for cell in cells.indices where cells[cell].hasMine && cells[cell].state != .flagged {
            cells[cell].state = .revealed
        }
    }

    private mutating func checkWin() {
        guard revealedCount == cells.count - mineCount else { return }
        status = .won
        for cell in cells.indices where cells[cell].hasMine {
            cells[cell].state = .flagged
        }
    }
}
