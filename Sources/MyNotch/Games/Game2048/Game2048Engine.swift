import Foundation

struct Game2048SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum Game2048Direction: CaseIterable {
    case left, right, up, down
}

struct Game2048Tile: Codable, Equatable, Identifiable {
    let id: Int
    var value: Int
    var row: Int
    var column: Int
    var isNew = false
    var isMerged = false
}

struct Game2048Snapshot: Codable, Equatable {
    var tiles: [Game2048Tile]
    var score: Int
    var hasReachedGoal: Bool
    var nextID: Int
}

private struct Game2048Slide {
    var tiles: [Game2048Tile]
    var gained: Int
    var reachedGoal: Bool
    var changed: Bool
}

struct Game2048Engine<Generator: RandomNumberGenerator> {
    static var size: Int { 4 }
    static var goal: Int { 2048 }

    private(set) var tiles: [Game2048Tile]
    private(set) var score: Int
    private(set) var hasReachedGoal: Bool
    private var nextID: Int
    private var random: Generator

    init(random: Generator) {
        self.random = random
        tiles = []
        score = 0
        hasReachedGoal = false
        nextID = 1
        spawnTile()
        spawnTile()
    }

    init(snapshot: Game2048Snapshot, random: Generator) {
        self.random = random
        tiles = snapshot.tiles.map { tile in
            var tile = tile
            tile.isNew = false
            tile.isMerged = false
            return tile
        }
        score = snapshot.score
        hasReachedGoal = snapshot.hasReachedGoal
        nextID = snapshot.nextID
    }

    var snapshot: Game2048Snapshot {
        Game2048Snapshot(tiles: tiles, score: score, hasReachedGoal: hasReachedGoal, nextID: nextID)
    }

    var grid: [[Int]] {
        let size = Self.size
        let values = Self.values(of: tiles)
        return (0..<size).map { row in Array(values[row * size..<(row + 1) * size]) }
    }

    var isOver: Bool {
        Game2048Direction.allCases.allSatisfy { !slide($0).changed }
    }

    mutating func reset() {
        tiles = []
        score = 0
        hasReachedGoal = false
        spawnTile()
        spawnTile()
    }

    @discardableResult
    mutating func move(_ direction: Game2048Direction) -> Bool {
        let result = slide(direction)
        guard result.changed else { return false }
        tiles = result.tiles
        score += result.gained
        hasReachedGoal = hasReachedGoal || result.reachedGoal
        spawnTile()
        return true
    }

    private func slide(_ direction: Game2048Direction) -> Game2048Slide {
        let size = Self.size
        var board = [Game2048Tile?](repeating: nil, count: size * size)
        for tile in tiles {
            board[tile.row * size + tile.column] = tile
        }

        var result: [Game2048Tile] = []
        var gained = 0
        var reachedGoal = false
        for lane in Self.lanes(direction) {
            var stack: [Game2048Tile] = []
            for cell in lane {
                guard var tile = board[cell.row * size + cell.column] else { continue }
                tile.isNew = false
                tile.isMerged = false
                if var last = stack.last, last.value == tile.value, !last.isMerged {
                    last.value *= 2
                    last.isMerged = true
                    stack[stack.count - 1] = last
                    gained += last.value
                    reachedGoal = reachedGoal || last.value == Self.goal
                } else {
                    stack.append(tile)
                }
            }
            for (slot, tile) in stack.enumerated() {
                var placed = tile
                placed.row = lane[slot].row
                placed.column = lane[slot].column
                result.append(placed)
            }
        }

        let changed = Self.values(of: result) != Self.values(of: tiles)
        return Game2048Slide(tiles: result, gained: gained, reachedGoal: reachedGoal, changed: changed)
    }

    private mutating func spawnTile() {
        let size = Self.size
        let occupied = Set(tiles.map { $0.row * size + $0.column })
        let empty = (0..<size * size).filter { !occupied.contains($0) }
        guard let cell = empty.randomElement(using: &random) else { return }
        let value = Double.random(in: 0..<1, using: &random) < 0.9 ? 2 : 4
        tiles.append(Game2048Tile(id: nextID, value: value, row: cell / size, column: cell % size, isNew: true))
        nextID += 1
    }

    private static func values(of tiles: [Game2048Tile]) -> [Int] {
        let size = Self.size
        var values = [Int](repeating: 0, count: size * size)
        for tile in tiles {
            values[tile.row * size + tile.column] = tile.value
        }
        return values
    }

    private static func lanes(_ direction: Game2048Direction) -> [[(row: Int, column: Int)]] {
        let forward = Array(0..<size)
        let backward = Array((0..<size).reversed())
        switch direction {
        case .left:
            return forward.map { row in forward.map { (row: row, column: $0) } }
        case .right:
            return forward.map { row in backward.map { (row: row, column: $0) } }
        case .up:
            return forward.map { column in forward.map { (row: $0, column: column) } }
        case .down:
            return forward.map { column in backward.map { (row: $0, column: column) } }
        }
    }
}
