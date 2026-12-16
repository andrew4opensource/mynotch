import Foundation
import Testing
@testable import MyNotch

struct Game2048Tests {
    private func makeEngine(_ rows: [[Int]], score: Int = 0) -> Game2048Engine<Game2048SplitMix64> {
        var tiles: [Game2048Tile] = []
        var id = 1
        for (row, values) in rows.enumerated() {
            for (column, value) in values.enumerated() where value > 0 {
                tiles.append(Game2048Tile(id: id, value: value, row: row, column: column))
                id += 1
            }
        }
        let snapshot = Game2048Snapshot(tiles: tiles, score: score, hasReachedGoal: false, nextID: 100)
        return Game2048Engine(snapshot: snapshot, random: Game2048SplitMix64(seed: 7))
    }

    private func position(of id: Int, in game: Game2048Engine<Game2048SplitMix64>) -> (row: Int, column: Int)? {
        game.tiles.first { $0.id == id }.map { (row: $0.row, column: $0.column) }
    }

    @Test func slidesLeft() {
        var game = makeEngine([
            [0, 0, 0, 0],
            [0, 0, 0, 2],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.left)
        #expect(moved)
        #expect(position(of: 1, in: game)?.row == 1)
        #expect(position(of: 1, in: game)?.column == 0)
    }

    @Test func slidesRight() {
        var game = makeEngine([
            [2, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.right)
        #expect(moved)
        #expect(position(of: 1, in: game)?.row == 0)
        #expect(position(of: 1, in: game)?.column == 3)
    }

    @Test func slidesUp() {
        var game = makeEngine([
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 2, 0],
        ])
        let moved = game.move(.up)
        #expect(moved)
        #expect(position(of: 1, in: game)?.row == 0)
        #expect(position(of: 1, in: game)?.column == 2)
    }

    @Test func slidesDown() {
        var game = makeEngine([
            [0, 4, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.down)
        #expect(moved)
        #expect(position(of: 1, in: game)?.row == 3)
        #expect(position(of: 1, in: game)?.column == 1)
    }

    @Test func mergesOnlyOncePerMove() {
        var game = makeEngine([
            [2, 2, 2, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.left)
        #expect(moved)
        #expect(game.grid[0][0] == 4)
        #expect(game.grid[0][1] == 2)
    }

    @Test func mergesPairsFromLeadingEdge() {
        var game = makeEngine([
            [2, 2, 4, 4],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.left)
        #expect(moved)
        #expect(game.grid[0][0] == 4)
        #expect(game.grid[0][1] == 8)
    }

    @Test func scoreAddsMergedValues() {
        var game = makeEngine([
            [2, 2, 4, 4],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.left)
        #expect(moved)
        #expect(game.score == 12)
    }

    @Test func noSpawnWhenNothingMoved() {
        var game = makeEngine([
            [2, 4, 8, 16],
            [4, 8, 16, 32],
            [8, 16, 32, 64],
            [2, 4, 0, 0],
        ])
        let before = game.tiles
        let moved = game.move(.left)
        #expect(!moved)
        #expect(game.tiles == before)
    }

    @Test func spawnsOneTileWhenBoardChanged() {
        var game = makeEngine([
            [2, 4, 8, 16],
            [4, 8, 16, 32],
            [8, 16, 32, 64],
            [2, 4, 0, 0],
        ])
        let count = game.tiles.count
        let moved = game.move(.right)
        #expect(moved)
        #expect(game.tiles.count == count + 1)
        let spawned = game.tiles.filter(\.isNew)
        #expect(spawned.count == 1)
        #expect(spawned.allSatisfy { $0.value == 2 || $0.value == 4 })
    }

    @Test func winIsDetectedWhenGoalTileMade() {
        var game = makeEngine([
            [1024, 1024, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        #expect(!game.hasReachedGoal)
        let moved = game.move(.left)
        #expect(moved)
        #expect(game.hasReachedGoal)
        #expect(game.grid[0][0] == 2048)
        #expect(!game.isOver)
    }

    @Test func nearGoalMergeIsNotAWin() {
        var game = makeEngine([
            [512, 512, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
        ])
        let moved = game.move(.left)
        #expect(moved)
        #expect(!game.hasReachedGoal)
    }

    @Test func fullBoardWithoutMergesIsGameOver() {
        let game = makeEngine([
            [2, 4, 2, 4],
            [4, 2, 4, 2],
            [2, 4, 2, 4],
            [4, 2, 4, 2],
        ])
        #expect(game.isOver)
    }

    @Test func fullBoardWithAdjacentPairIsNotGameOver() {
        let game = makeEngine([
            [2, 4, 2, 4],
            [4, 2, 4, 2],
            [2, 4, 2, 4],
            [4, 2, 4, 4],
        ])
        #expect(!game.isOver)
    }

    @Test func movesAreRejectedWhenGameOver() {
        var game = makeEngine([
            [2, 4, 2, 4],
            [4, 2, 4, 2],
            [2, 4, 2, 4],
            [4, 2, 4, 2],
        ])
        let before = game.tiles
        for direction in Game2048Direction.allCases {
            let moved = game.move(direction)
            #expect(!moved)
        }
        #expect(game.tiles == before)
    }

    @Test func snapshotRoundTripsThroughJSON() throws {
        let game = makeEngine([
            [2, 4, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 0],
            [0, 0, 0, 8],
        ], score: 40)
        let data = try JSONEncoder().encode(game.snapshot)
        let restored = try JSONDecoder().decode(Game2048Snapshot.self, from: data)
        #expect(restored == game.snapshot)
    }
}
