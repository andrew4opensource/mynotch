import Testing
@testable import MyNotch

struct SnakeEngineTests {
    private let offBoardFood = SnakePoint(x: 40, y: 8)

    private func engine(
        body: [SnakePoint] = SnakeEngine.startBody,
        direction: SnakeDirection = .right,
        food: SnakePoint? = SnakePoint(x: 40, y: 8),
        seed: UInt64 = 3
    ) -> SnakeEngine {
        var game = SnakeEngine(random: SnakeSplitMix64(seed: seed), body: body, direction: direction, food: food)
        game.turn(direction)
        return game
    }

    @Test func stepMovesHeadOneCellAndKeepsLength() {
        var game = engine()
        game.step()
        #expect(game.body == [SnakePoint(x: 11, y: 5), SnakePoint(x: 10, y: 5), SnakePoint(x: 9, y: 5)])
    }

    @Test func idleUntilFirstArrowKey() {
        var game = SnakeEngine(random: SnakeSplitMix64(seed: 1), food: offBoardFood)
        game.step()
        #expect(game.phase == .ready)
        #expect(game.body == SnakeEngine.startBody)
        game.turn(.up)
        #expect(game.phase == .running)
        #expect(game.direction == .up)
    }

    @Test func eatingFoodGrowsSnakeAndScores() throws {
        var game = engine(food: SnakePoint(x: 11, y: 5))
        game.step()
        #expect(game.body.count == 4)
        #expect(game.body.first == SnakePoint(x: 11, y: 5))
        #expect(game.score == 1)
        #expect(game.best == 1)
        let food = try #require(game.food)
        #expect(!game.body.contains(food))
    }

    @Test func movingWithoutFoodKeepsScore() {
        var game = engine()
        game.step()
        #expect(game.score == 0)
        #expect(game.body.count == 3)
    }

    @Test func reversalIsIgnored() {
        var game = engine()
        game.turn(.left)
        game.step()
        #expect(game.direction == .right)
        #expect(game.phase == .running)
        #expect(game.body.first == SnakePoint(x: 11, y: 5))
    }

    @Test func buffersAtMostTwoQueuedTurns() {
        var game = engine()
        game.turn(.up)
        game.turn(.left)
        game.turn(.down)
        game.step()
        game.step()
        game.step()
        #expect(game.body.first == SnakePoint(x: 8, y: 4))
        #expect(game.direction == .left)
    }

    @Test func rejectsReversalAgainstQueuedTurn() {
        var game = engine()
        game.turn(.up)
        game.turn(.down)
        game.step()
        #expect(game.body.first == SnakePoint(x: 10, y: 4))
        #expect(game.phase == .running)
    }

    @Test func rightWallEndsGame() {
        var game = engine(body: [SnakePoint(x: 43, y: 5), SnakePoint(x: 42, y: 5), SnakePoint(x: 41, y: 5)])
        game.step()
        #expect(game.phase == .over)
    }

    @Test func topWallEndsGame() {
        var game = engine(body: [SnakePoint(x: 5, y: 0), SnakePoint(x: 5, y: 1), SnakePoint(x: 5, y: 2)], direction: .up)
        game.step()
        #expect(game.phase == .over)
    }

    @Test func leftWallEndsGame() {
        var game = engine(body: [SnakePoint(x: 0, y: 5), SnakePoint(x: 1, y: 5), SnakePoint(x: 2, y: 5)], direction: .left)
        game.step()
        #expect(game.phase == .over)
    }

    @Test func runningIntoOwnBodyEndsGame() {
        let loop = [
            SnakePoint(x: 5, y: 5), SnakePoint(x: 6, y: 5), SnakePoint(x: 6, y: 4),
            SnakePoint(x: 5, y: 4), SnakePoint(x: 4, y: 4), SnakePoint(x: 4, y: 5),
        ]
        var game = engine(body: loop, direction: .up)
        game.step()
        #expect(game.phase == .over)
    }

    @Test func enteringVacatedTailCellIsSafe() {
        let square = [
            SnakePoint(x: 5, y: 5), SnakePoint(x: 5, y: 4),
            SnakePoint(x: 4, y: 4), SnakePoint(x: 4, y: 5),
        ]
        var game = engine(body: square, direction: .left)
        game.step()
        #expect(game.phase == .running)
        #expect(game.body.first == SnakePoint(x: 4, y: 5))
    }

    @Test func foodSpawnsOnFreeCellInBounds() throws {
        for seed in UInt64(1)...50 {
            let game = SnakeEngine(random: SnakeSplitMix64(seed: seed))
            let food = try #require(game.food)
            #expect(!game.body.contains(food))
            #expect((0..<SnakeEngine.columns).contains(food.x))
            #expect((0..<SnakeEngine.rows).contains(food.y))
        }
    }

    @Test func foodAvoidsBodyWhenSpawnedAfterEating() throws {
        var game = engine(food: SnakePoint(x: 11, y: 5), seed: 9)
        game.step()
        let food = try #require(game.food)
        #expect(!game.body.contains(food))
        #expect(food != SnakePoint(x: 11, y: 5))
    }

    @Test func pauseFreezesMovement() {
        var game = engine()
        game.togglePause()
        #expect(game.phase == .paused)
        game.step()
        #expect(game.body == SnakeEngine.startBody)
        game.togglePause()
        #expect(game.phase == .running)
    }

    @Test func restartKeepsBestAndResetsBoard() {
        var game = engine(body: [SnakePoint(x: 0, y: 5), SnakePoint(x: 1, y: 5), SnakePoint(x: 2, y: 5)], direction: .left)
        game.best = 7
        game.step()
        #expect(game.phase == .over)
        game.restart()
        #expect(game.phase == .ready)
        #expect(game.best == 7)
        #expect(game.score == 0)
        #expect(game.body == SnakeEngine.startBody)
    }

    @Test func restartIsIgnoredWhileRunning() {
        var game = engine()
        game.restart()
        #expect(game.phase == .running)
    }
}
