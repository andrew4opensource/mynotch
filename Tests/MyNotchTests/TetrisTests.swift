import Foundation
import Testing
@testable import MyNotch

struct TetrisSeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct TetrisTests {
    private func engine(seed: UInt64 = 1) -> TetrisEngine {
        TetrisEngine(rng: TetrisSeededGenerator(state: seed))
    }

    private func fillColumn(_ engine: inout TetrisEngine, _ x: Int) {
        for y in 0..<TetrisEngine.rows { engine.board[y][x] = .i }
    }

    @Test func allKindsHaveFourCellsInEveryRotation() {
        for kind in TetrisKind.allCases {
            for rotation in 0..<4 {
                let cells = kind.cells(rotation: rotation)
                #expect(Set(cells).count == 4)
                #expect(cells.allSatisfy { $0.x >= 0 && $0.x < kind.boxSize && $0.y >= 0 && $0.y < kind.boxSize })
            }
        }
    }

    @Test func fourClockwiseRotationsReturnToStart() {
        for kind in TetrisKind.allCases {
            #expect(Set(kind.cells(rotation: 4)) == Set(kind.cells(rotation: 0)))
        }
    }

    @Test func iPieceSpawnsVerticalAndRotatesToHorizontal() {
        let vertical = TetrisKind.i.cells(rotation: 0)
        #expect(Set(vertical.map(\.x)).count == 1)
        #expect(Set(vertical.map(\.y)).count == 4)
        let horizontal = TetrisKind.i.cells(rotation: 1)
        #expect(Set(horizontal.map(\.y)).count == 1)
        #expect(Set(horizontal.map(\.x)).count == 4)
    }

    @Test func clockwiseThenCounterClockwiseRestores() {
        var game = engine()
        game.current = TetrisPiece(kind: .t, x: 8, y: 3)
        let start = game.current
        let moved1 = game.rotate(clockwise: true)
        #expect(moved1)
        #expect(game.current?.rotation == 1)
        let moved2 = game.rotate(clockwise: false)
        #expect(moved2)
        #expect(game.current == start)
    }

    @Test func rotationKicksOffRightWall() {
        var game = engine()
        game.current = TetrisPiece(kind: .i, x: 18, y: 3)
        #expect(game.current?.cells.allSatisfy { $0.x == 19 } == true)
        let moved3 = game.rotate(clockwise: true)
        #expect(moved3)
        #expect(game.current?.x == 16)
        #expect(game.current?.cells.allSatisfy { $0.x >= 0 && $0.x < TetrisEngine.columns } == true)
    }

    @Test func rotationKicksOffTopWall() {
        var game = engine()
        game.current = TetrisPiece(kind: .i, rotation: 1, x: 5, y: 9)
        #expect(game.fits(game.current!) == false)
        game.current = TetrisPiece(kind: .i, rotation: 0, x: 5, y: 6)
        let moved4 = game.rotate(clockwise: true)
        #expect(moved4)
        #expect(game.current!.cells.allSatisfy { $0.y >= 0 && $0.y < TetrisEngine.rows })
    }

    @Test func rotationFailsWhenFullyBlocked() {
        var game = engine()
        for y in 0..<TetrisEngine.rows {
            for x in 0..<TetrisEngine.columns { game.board[y][x] = .z }
        }
        let piece = TetrisPiece(kind: .t, x: 5, y: 3)
        for point in piece.cells { game.board[point.y][point.x] = nil }
        game.current = piece
        let moved5 = game.rotate(clockwise: true)
        #expect(!moved5)
        #expect(game.current == piece)
    }

    @Test func movesAreBlockedByWallsAndStack() {
        var game = engine()
        game.current = TetrisPiece(kind: .o, x: 0, y: 0)
        let moved6 = game.shift(-1)
        #expect(!moved6)
        let moved7 = game.move(dx: -1, dy: 0)
        #expect(!moved7)
        game.current = TetrisPiece(kind: .o, x: 18, y: 4)
        let moved8 = game.move(dx: 1, dy: 0)
        #expect(!moved8)
        game.board[4][17] = .i
        game.current = TetrisPiece(kind: .o, x: 15, y: 4)
        let moved9 = game.move(dx: 1, dy: 0)
        #expect(!moved9)
    }

    @Test func hardDropMovesRightAndLocksAgainstWall() {
        var game = engine()
        game.current = TetrisPiece(kind: .o, x: 0, y: 4)
        game.hardDrop()
        #expect(game.board[4][19] == .o)
        #expect(game.board[5][18] == .o)
        #expect(game.score == 2 * 18)
        #expect(game.current != nil)
    }

    @Test func ghostSitsAtLandingPosition() {
        var game = engine()
        game.current = TetrisPiece(kind: .o, x: 0, y: 4)
        #expect(game.ghost?.x == 18)
    }

    @Test func clearingColumnShiftsLeftSideRightOnly() {
        var game = engine()
        fillColumn(&game, 10)
        game.board[2][5] = .t
        game.board[7][15] = .s
        game.current = TetrisPiece(kind: .o, x: 0, y: 0)
        game.lock()
        #expect(game.lines == 1)
        #expect(game.board[2][6] == .t)
        #expect(game.board[7][15] == .s)
        #expect(game.board[2][5] == nil)
    }

    @Test func clearingMultipleColumnsShiftsByCount() {
        var game = engine()
        fillColumn(&game, 17)
        fillColumn(&game, 18)
        game.board[3][1] = .j
        game.board[3][19] = .l
        game.current = TetrisPiece(kind: .o, x: 8, y: 8)
        game.lock()
        #expect(game.lines == 2)
        #expect(game.board[3][3] == .j)
        #expect(game.board[3][19] == .l)
    }

    @Test func scoringTable() {
        #expect(TetrisEngine.lineScore(1) == 100)
        #expect(TetrisEngine.lineScore(2) == 300)
        #expect(TetrisEngine.lineScore(3) == 500)
        #expect(TetrisEngine.lineScore(4) == 800)
    }

    @Test func tetrisIsWorthEightHundredAtLevelOne() {
        var game = engine()
        for x in 12..<16 { fillColumn(&game, x) }
        game.current = TetrisPiece(kind: .o, x: 0, y: 0)
        game.lock()
        #expect(game.lines == 4)
        #expect(game.score == 800)
    }

    @Test func scoreUsesLevelMultiplier() {
        var game = engine()
        game.lines = 10
        #expect(game.level == 2)
        fillColumn(&game, 12)
        fillColumn(&game, 13)
        game.current = TetrisPiece(kind: .o, x: 0, y: 0)
        game.lock()
        #expect(game.score == 600)
        #expect(game.lines == 12)
    }

    @Test func levelRisesEveryTenLines() {
        var game = engine()
        game.lines = 9
        #expect(game.level == 1)
        fillColumn(&game, 12)
        game.current = TetrisPiece(kind: .o, x: 0, y: 0)
        game.lock()
        #expect(game.level == 2)
    }

    @Test func gravityGetsFasterWithLevel() {
        #expect(TetrisEngine.gravityInterval(level: 5) < TetrisEngine.gravityInterval(level: 1))
        #expect(TetrisEngine.gravityInterval(level: 99) > 0)
    }

    @Test func gravityMovesPieceRight() {
        var game = engine()
        let startX = game.current!.x
        game.advance(by: TetrisEngine.gravityInterval(level: 1) + 0.001)
        #expect(game.current!.x == startX + 1)
    }

    @Test func softDropScoresOnePerCell() {
        var game = engine()
        let moved10 = game.softDrop()
        #expect(moved10)
        #expect(game.score == 1)
    }

    @Test func bagDealsEachKindOncePerSevenPieces() {
        for seed in 1...20 {
            let game = engine(seed: UInt64(seed))
            let sequence = [game.current!.kind] + game.upcoming(13)
            #expect(Set(sequence[0..<7]).count == 7)
            #expect(Set(sequence[7..<14]).count == 7)
        }
    }

    @Test func bagStaysFairAcrossManyLocks() {
        var game = engine(seed: 42)
        var dealt = [game.current!.kind]
        for _ in 0..<20 {
            game.current = TetrisPiece(kind: game.current!.kind, x: 0, y: 4)
            game.board = Array(repeating: Array(repeating: nil, count: TetrisEngine.columns), count: TetrisEngine.rows)
            game.hardDrop()
            dealt.append(game.current!.kind)
        }
        for start in stride(from: 0, to: 21 - 7, by: 7) {
            #expect(Set(dealt[start..<start + 7]).count == 7)
        }
    }

    @Test func sameSeedGivesSameSequence() {
        #expect(engine(seed: 7).upcoming(14) == engine(seed: 7).upcoming(14))
    }

    @Test func holdSwapsAndLocksUntilNextPiece() {
        var game = engine()
        let first = game.current!.kind
        let second = game.upcoming(1)[0]
        game.holdPiece()
        #expect(game.hold == first)
        #expect(game.current?.kind == second)
        game.holdPiece()
        #expect(game.hold == first)
        #expect(game.current?.kind == second)
        game.hardDrop()
        game.holdPiece()
        #expect(game.current?.kind == first)
    }

    @Test func gameOverWhenNextPieceCannotSpawn() {
        var game = engine()
        for x in 1...2 {
            for y in 2..<8 { game.board[y][x] = .z }
        }
        game.current = TetrisPiece(kind: .o, x: 18, y: 0)
        game.lock()
        #expect(game.isGameOver)
    }

    @Test func gameOverStopsInput() {
        var game = engine()
        for x in 1...2 {
            for y in 2..<8 { game.board[y][x] = .z }
        }
        game.current = TetrisPiece(kind: .o, x: 18, y: 0)
        game.lock()
        let score = game.score
        game.hardDrop()
        game.holdPiece()
        let moved11 = game.shift(1)
        #expect(!moved11)
        let moved12 = game.rotate(clockwise: true)
        #expect(!moved12)
        game.advance(by: 5)
        #expect(game.score == score)
    }
}
