import Testing
@testable import MyNotch

struct MinesweeperTests {
    private func makeEngine(_ difficulty: MinesweeperDifficulty = .easy, seed: UInt64 = 7) -> MinesweeperEngine {
        MinesweeperEngine(difficulty: difficulty, random: MinesweeperSplitMix64(seed: seed))
    }

    private func started(_ difficulty: MinesweeperDifficulty = .easy, seed: UInt64 = 7, at index: Int = 0) -> MinesweeperEngine {
        var engine = makeEngine(difficulty, seed: seed)
        engine.reveal(index)
        return engine
    }

    private func mineIndices(_ engine: MinesweeperEngine) -> [Int] {
        engine.cells.indices.filter { engine.cells[$0].hasMine }
    }

    private func safeIndices(_ engine: MinesweeperEngine) -> [Int] {
        engine.cells.indices.filter { !engine.cells[$0].hasMine }
    }

    @Test func presetsMatchBoardSize() {
        #expect(MinesweeperDifficulty.easy.columns == 20 && MinesweeperDifficulty.easy.rows == 8 && MinesweeperDifficulty.easy.mineCount == 16)
        #expect(MinesweeperDifficulty.medium.columns == 30 && MinesweeperDifficulty.medium.rows == 8 && MinesweeperDifficulty.medium.mineCount == 36)
        #expect(MinesweeperDifficulty.hard.columns == 40 && MinesweeperDifficulty.hard.rows == 8 && MinesweeperDifficulty.hard.mineCount == 60)
        for difficulty in MinesweeperDifficulty.allCases {
            #expect(makeEngine(difficulty).cells.count == difficulty.columns * difficulty.rows)
        }
    }

    @Test func minesArePlacedOnlyAfterFirstClick() {
        let engine = makeEngine()
        #expect(mineIndices(engine).isEmpty)
        #expect(engine.status == .ready)
    }

    @Test func firstClickIsAlwaysSafeAndExactMineCountIsPlaced() {
        for difficulty in MinesweeperDifficulty.allCases {
            let engine0 = makeEngine(difficulty)
            let clicks = [0, engine0.cells.count / 2, engine0.cells.count - 1]
            for seed in UInt64(1)...60 {
                for click in clicks {
                    let engine = started(difficulty, seed: seed, at: click)
                    #expect(mineIndices(engine).count == difficulty.mineCount)
                    #expect(!engine.cells[click].hasMine)
                    #expect(engine.neighbors(of: click).allSatisfy { !engine.cells[$0].hasMine })
                    #expect(engine.status == .playing)
                }
            }
        }
    }

    @Test func sameSeedProducesSameLayout() {
        let first = started(.hard, seed: 42, at: 100)
        let second = started(.hard, seed: 42, at: 100)
        #expect(first.cells == second.cells)
    }

    @Test func neighborCountsMatchAdjacentMines() {
        let engine = started(.hard, seed: 3, at: 45)
        for index in engine.cells.indices {
            let expected = engine.neighbors(of: index).filter { engine.cells[$0].hasMine }.count
            #expect(engine.cells[index].adjacentMines == expected)
        }
    }

    @Test func neighborCountDependsOnPosition() {
        let engine = makeEngine(.hard)
        #expect(engine.neighbors(of: 0).count == 3)
        #expect(engine.neighbors(of: 1).count == 5)
        #expect(engine.neighbors(of: engine.cellIndex(column: 5, row: 3)).count == 8)
        #expect(engine.neighbors(of: engine.cellIndex(column: 39, row: 7)).count == 3)
    }

    @Test func floodFillRevealsZeroRegionAndItsBoundary() {
        for seed in UInt64(1)...30 {
            let engine = started(.easy, seed: seed, at: 0)
            #expect(engine.cells[0].adjacentMines == 0)
            #expect(engine.revealedCount > 1)
            for index in engine.cells.indices where engine.cells[index].state == .revealed && engine.cells[index].adjacentMines == 0 {
                #expect(engine.neighbors(of: index).allSatisfy { engine.cells[$0].state == .revealed })
            }
        }
    }

    @Test func revealingNumberCellDoesNotFlood() throws {
        let engine = started(.easy, seed: 5, at: 0)
        let numbered = try #require(engine.cells.indices.first {
            engine.cells[$0].state == .hidden && engine.cells[$0].adjacentMines > 0 && !engine.cells[$0].hasMine
        })
        var copy = engine
        let before = copy.revealedCount
        copy.reveal(numbered)
        #expect(copy.revealedCount == before + 1)
    }

    @Test func flagsTrackMinesLeftAndIgnoreRevealedCells() throws {
        var engine = started(.easy, seed: 9, at: 0)
        let hidden = try #require(engine.cells.indices.first { engine.cells[$0].state == .hidden })
        engine.toggleFlag(hidden)
        #expect(engine.flagCount == 1)
        #expect(engine.minesLeft == 15)
        engine.toggleFlag(hidden)
        #expect(engine.flagCount == 0)

        engine.toggleFlag(0)
        #expect(engine.flagCount == 0)

        engine.toggleFlag(hidden)
        engine.reveal(hidden)
        #expect(engine.cells[hidden].state == .flagged)
    }

    @Test func chordRevealsNeighborsWhenFlagsMatch() throws {
        var engine = started(.easy, seed: 11, at: 0)
        let number = try #require(engine.cells.indices.first {
            engine.cells[$0].state == .revealed && engine.cells[$0].adjacentMines > 0
        })
        let mines = engine.neighbors(of: number).filter { engine.cells[$0].hasMine }
        for mine in mines { engine.toggleFlag(mine) }
        engine.chord(number)
        #expect(engine.status == .playing)
        #expect(engine.neighbors(of: number).allSatisfy { engine.cells[$0].state != .hidden })
    }

    @Test func chordDoesNothingWhenFlagsDoNotMatch() throws {
        var engine = started(.easy, seed: 11, at: 0)
        let number = try #require(engine.cells.indices.first {
            engine.cells[$0].state == .revealed && engine.cells[$0].adjacentMines > 0
        })
        let before = engine.cells
        engine.chord(number)
        #expect(engine.cells == before)
        #expect(engine.status == .playing)
    }

    @Test func chordWithWrongFlagHitsMine() throws {
        var found: (engine: MinesweeperEngine, number: Int, safe: Int)?
        search: for seed in UInt64(1)...200 {
            let engine = started(.easy, seed: seed, at: 0)
            for number in engine.cells.indices where engine.cells[number].state == .revealed && engine.cells[number].adjacentMines == 1 {
                let hiddenNeighbors = engine.neighbors(of: number).filter { engine.cells[$0].state == .hidden }
                let hasMine = hiddenNeighbors.contains { engine.cells[$0].hasMine }
                if let safe = hiddenNeighbors.first(where: { !engine.cells[$0].hasMine }), hasMine {
                    found = (engine, number, safe)
                    break search
                }
            }
        }
        let target = try #require(found)
        var engine = target.engine
        engine.toggleFlag(target.safe)
        engine.chord(target.number)
        #expect(engine.status == .lost)
    }

    @Test func flagOnSafeCellIsWrongAfterLoss() throws {
        var engine = started(.easy, seed: 13, at: 0)
        let mine = try #require(mineIndices(engine).first)
        let safe = try #require(engine.cells.indices.first { engine.cells[$0].state == .hidden && !engine.cells[$0].hasMine })
        engine.toggleFlag(safe)
        engine.reveal(mine)
        #expect(engine.status == .lost)
        #expect(engine.explodedIndex == mine)
        #expect(engine.isWrongFlag(safe))
        #expect(!engine.isWrongFlag(mine))
        for index in mineIndices(engine) {
            #expect(engine.cells[index].state != .hidden)
        }
    }

    @Test func losingFreezesBoardAgainstFurtherInput() throws {
        var engine = started(.easy, seed: 13, at: 0)
        let mine = try #require(mineIndices(engine).first)
        engine.reveal(mine)
        let snapshot = engine.cells
        let hidden = try #require(engine.cells.indices.first { engine.cells[$0].state == .hidden && !engine.cells[$0].hasMine })
        engine.reveal(hidden)
        engine.toggleFlag(hidden)
        #expect(engine.cells == snapshot)
        #expect(engine.status == .lost)
    }

    @Test func revealingAllSafeCellsWinsAndFlagsMines() {
        var engine = started(.medium, seed: 21, at: 0)
        for index in safeIndices(engine) {
            engine.reveal(index)
        }
        #expect(engine.status == .won)
        #expect(engine.isOver)
        #expect(mineIndices(engine).allSatisfy { engine.cells[$0].state == .flagged })
        #expect(engine.minesLeft == 0)
    }

    @Test func flaggedSafeCellBlocksWinUntilUnflagged() throws {
        var engine = started(.easy, seed: 17, at: 0)
        let safe = try #require(engine.cells.indices.first { engine.cells[$0].state == .hidden && !engine.cells[$0].hasMine })
        engine.toggleFlag(safe)
        for index in safeIndices(engine) where index != safe {
            engine.reveal(index)
        }
        #expect(engine.status == .playing)
        engine.toggleFlag(safe)
        engine.reveal(safe)
        #expect(engine.status == .won)
    }
}
