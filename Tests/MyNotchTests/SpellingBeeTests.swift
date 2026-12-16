import Foundation
import Testing
@testable import MyNotch

struct SpellingBeeTests {
    private static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/MyNotch/Games/SpellingBee")

    private static let bundled = try! SpellingBeeDictionary.load(
        wordsURL: folder.appending(path: "words.txt"),
        pangramsURL: folder.appending(path: "pangrams.txt")
    )

    private let puzzle = SpellingBeePuzzle(center: "a", outer: ["c", "e", "l", "n", "r", "t"])
    private let small = SpellingBeeDictionary(
        words: ["cart", "care", "rental", "central", "centrals", "late", "ant", "tear", "clean", "learn", "net"],
        seeds: []
    )

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func scoresFourLetterWordsOnePointAndLongerByLength() {
        #expect(SpellingBeeScoring.points(for: "cart", puzzle: puzzle) == 1)
        #expect(SpellingBeeScoring.points(for: "clean", puzzle: puzzle) == 5)
        #expect(SpellingBeeScoring.points(for: "learn", puzzle: puzzle) == 5)
        #expect(SpellingBeeScoring.points(for: "ant", puzzle: puzzle) == 0)
    }

    @Test func pangramEarnsBonus() {
        #expect(SpellingBeeScoring.isPangram("central", puzzle: puzzle))
        #expect(!SpellingBeeScoring.isPangram("clean", puzzle: puzzle))
        #expect(SpellingBeeScoring.points(for: "central", puzzle: puzzle) == 7 + 7)
        #expect(SpellingBeeScoring.points(for: "centrals", puzzle: puzzle) == 8)
    }

    @Test func validationRules() {
        #expect(small.check("ant", puzzle: puzzle, found: []) == .tooShort)
        #expect(small.check("net", puzzle: puzzle, found: []) == .tooShort)
        #expect(small.check("cent", puzzle: puzzle, found: []) == .missingCenter)
        #expect(small.check("zebra", puzzle: puzzle, found: []) == .badLetters)
        #expect(small.check("lance", puzzle: puzzle, found: []) == .notInList)
        #expect(small.check("cart", puzzle: puzzle, found: ["cart"]) == .alreadyFound)
        #expect(small.check("CART", puzzle: puzzle, found: []) == .accepted(points: 1, isPangram: false))
        #expect(small.check("rental", puzzle: puzzle, found: []) == .accepted(points: 6, isPangram: false))
        #expect(small.check("central", puzzle: puzzle, found: []) == .accepted(points: 14, isPangram: true))
    }

    @Test func lettersMayBeReused() {
        let dictionary = SpellingBeeDictionary(words: ["tatter", "attar"], seeds: [])
        let puzzle = SpellingBeePuzzle(center: "a", outer: ["t", "e", "r", "n", "l", "c"])
        #expect(dictionary.check("tatter", puzzle: puzzle, found: []) == .accepted(points: 6, isPangram: false))
    }

    @Test func validWordsRequireCenterAndAllowedLetters() {
        let valid = Set(small.validWords(for: puzzle))
        #expect(valid == ["cart", "care", "rental", "central", "late", "tear", "clean", "learn"])
        #expect(small.maxScore(for: puzzle) == 1 + 1 + 6 + 14 + 1 + 1 + 5 + 5)
    }

    @Test func ranksFollowPercentOfMaxScore() {
        #expect(SpellingBeeScoring.rank(score: 0, maxScore: 100).name == "Beginner")
        #expect(SpellingBeeScoring.rank(score: 2, maxScore: 100).name == "Good Start")
        #expect(SpellingBeeScoring.rank(score: 8, maxScore: 100).name == "Good")
        #expect(SpellingBeeScoring.rank(score: 39, maxScore: 100).name == "Nice")
        #expect(SpellingBeeScoring.rank(score: 70, maxScore: 100).name == "Genius")
        #expect(SpellingBeeScoring.rank(score: 100, maxScore: 100).name == "Queen Bee")
        #expect(SpellingBeeScoring.rank(score: 5, maxScore: 0).name == "Beginner")
    }

    @Test func puzzleIDRoundTrips() {
        #expect(puzzle.id == "acelnrt")
        #expect(SpellingBeePuzzle(id: puzzle.id)?.center == "a")
        #expect(SpellingBeePuzzle(id: "aab") == nil)
    }

    @Test func parsesSeedLines() {
        let seed = SpellingBeeDictionary.parseSeed("aceilnr ai")
        #expect(seed == SpellingBeeSeed(letters: "aceilnr", centers: ["a", "i"]))
        #expect(SpellingBeeDictionary.parseSeed("short a") == nil)
    }

    @Test func dailyPuzzleIsStablePerDate() throws {
        let calendar = Calendar(identifier: .gregorian)
        let morning = calendar.date(from: DateComponents(year: 2026, month: 3, day: 14, hour: 6))!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 3, day: 14, hour: 22))!
        let first = SpellingBeePuzzleFactory.daily(for: morning, calendar: calendar, dictionary: Self.bundled)
        let second = SpellingBeePuzzleFactory.daily(for: evening, calendar: calendar, dictionary: Self.bundled)
        #expect(first != nil)
        #expect(first == second)
        #expect(first?.outer == second?.outer)
    }

    @Test func dailyPuzzlesVaryAcrossDates() {
        let ids = Set((1...20).compactMap { SpellingBeePuzzleFactory.daily(for: date(2026, 5, $0), dictionary: Self.bundled)?.id })
        #expect(ids.count >= 15)
    }

    @Test func generatedPuzzlesAreFair() {
        for day in 1...28 {
            let puzzle = SpellingBeePuzzleFactory.daily(for: date(2026, 6, day), dictionary: Self.bundled)
            #expect(puzzle != nil)
            guard let puzzle else { continue }
            #expect(Self.bundled.validWords(for: puzzle).count >= SpellingBeeDictionary.minimumWords)
            #expect(Self.bundled.maxScore(for: puzzle) <= SpellingBeeDictionary.maximumScore)
            #expect(Self.bundled.validWords(for: puzzle).contains { SpellingBeeScoring.isPangram($0, puzzle: puzzle) })
            #expect(puzzle.letters.count == 7 && Set(puzzle.letters).count == 7)
        }
    }

    @Test func derivedSeedsMatchFairness() {
        let dictionary = SpellingBeeDictionary(words: Self.bundled.words.sorted())
        #expect(!dictionary.seeds.isEmpty)
        for seed in dictionary.seeds.prefix(20) {
            for center in seed.centers {
                let puzzle = SpellingBeePuzzle(center: center, outer: seed.letters.filter { $0 != center })
                #expect(dictionary.isFair(puzzle))
            }
        }
    }

    @MainActor
    @Test func foundWordsPersistPerPuzzle() throws {
        let suite = "spellingbee-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixed = date(2026, 7, 4)

        let first = SpellingBeeModel(defaults: defaults, now: { fixed })
        first.attach(Self.bundled)
        let puzzle = try #require(first.puzzle)
        let word = try #require(Self.bundled.validWords(for: puzzle).first)
        for letter in word { first.type(letter) }
        first.submit()
        #expect(first.found == [word])
        #expect(first.score > 0)

        let relaunched = SpellingBeeModel(defaults: defaults, now: { fixed })
        relaunched.attach(Self.bundled)
        #expect(relaunched.puzzle == puzzle)
        #expect(relaunched.found == [word])
    }
}
