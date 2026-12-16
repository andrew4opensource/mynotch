import Foundation
import Observation

@MainActor
@Observable
final class SpellingBeeModel {
    enum Phase { case loading, ready, failed }

    struct Feedback: Equatable {
        enum Tone { case good, pangram, bad }
        let id = UUID()
        let text: String
        let tone: Tone
    }

    static let gameID = "spellingBee"

    private(set) var phase: Phase = .loading
    private(set) var puzzle: SpellingBeePuzzle?
    private(set) var outerOrder: [Character] = []
    private(set) var input = ""
    private(set) var found: [String] = []
    private(set) var feedback: Feedback?
    private(set) var isDaily = true
    private(set) var validCount = 0
    private(set) var maxScore = 0

    private var dictionary: SpellingBeeDictionary?
    private let defaults: UserDefaults
    private let now: () -> Date

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.now = now
    }

    var score: Int {
        guard let puzzle else { return 0 }
        return found.reduce(0) { $0 + SpellingBeeScoring.points(for: $1, puzzle: puzzle) }
    }

    var rank: SpellingBeeScoring.Rank { SpellingBeeScoring.rank(score: score, maxScore: maxScore) }

    var rankProgress: Double {
        guard maxScore > 0 else { return 0 }
        return min(1, Double(score) / Double(maxScore))
    }

    var pangramCount: Int {
        guard let puzzle else { return 0 }
        return found.filter { SpellingBeeScoring.isPangram($0, puzzle: puzzle) }.count
    }

    func start() async {
        guard dictionary == nil else { return }
        let loaded = await Task.detached(priority: .userInitiated) { () -> SpellingBeeDictionary? in
            guard let words = Bundle.main.url(forResource: "words", withExtension: "txt") else { return nil }
            let pangrams = Bundle.main.url(forResource: "pangrams", withExtension: "txt")
            guard var dictionary = try? SpellingBeeDictionary.load(wordsURL: words, pangramsURL: pangrams) else { return nil }
            if let url = Bundle.main.url(forResource: "enable", withExtension: "txt"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                dictionary.extra = Set(text.split(whereSeparator: \.isNewline).map(String.init))
            }
            return dictionary
        }.value
        attach(loaded)
    }

    func attach(_ loaded: SpellingBeeDictionary?) {
        guard let loaded, let daily = SpellingBeePuzzleFactory.daily(for: now(), dictionary: loaded) else {
            phase = .failed
            return
        }
        dictionary = loaded
        isDaily = true
        setPuzzle(daily, dictionary: loaded)
    }

    func showDaily() {
        guard let dictionary, let daily = SpellingBeePuzzleFactory.daily(for: now(), dictionary: dictionary) else { return }
        isDaily = true
        setPuzzle(daily, dictionary: dictionary)
    }

    func newRandomPuzzle() {
        guard let dictionary, let random = SpellingBeePuzzleFactory.random(dictionary: dictionary) else { return }
        isDaily = false
        setPuzzle(random, dictionary: dictionary)
    }

    func type(_ letter: Character) {
        guard let puzzle, puzzle.letters.contains(letter), input.count < 24 else { return }
        input.append(letter)
        feedback = nil
    }

    func deleteLast() {
        guard !input.isEmpty else { return }
        input.removeLast()
        feedback = nil
    }

    func shuffle() {
        outerOrder.shuffle()
    }

    func submit() {
        guard let puzzle, let dictionary, !input.isEmpty else { return }
        let word = input
        switch dictionary.check(word, puzzle: puzzle, found: Set(found), isKnown: SystemSpellCheck.isWord) {
        case .accepted(let points, let isPangram):
            found.insert(word, at: 0)
            persist()
            if isPangram {
                show("Pangram! +\(points)", .pangram)
            } else {
                show(Self.praise(points: points), .good, suffix: " +\(points)")
            }
        case .tooShort: show("Too short", .bad)
        case .missingCenter: show("Missing center letter", .bad)
        case .badLetters: show("Bad letters", .bad)
        case .notInList: show("Not in word list", .bad)
        case .alreadyFound: show("Already found", .bad)
        }
        input = ""
    }

    private static func isAccepted(_ result: SpellingBeeWordResult) -> Bool {
        if case .accepted = result { return true }
        return false
    }

    static func praise(points: Int) -> String {
        switch points {
        case ...1: "Good"
        case 2...5: "Nice"
        default: "Great"
        }
    }

    static func storageName(for puzzle: SpellingBeePuzzle) -> String { "found.\(puzzle.id)" }

    private func setPuzzle(_ puzzle: SpellingBeePuzzle, dictionary: SpellingBeeDictionary) {
        let valid = dictionary.validWords(for: puzzle)
        self.puzzle = puzzle
        outerOrder = puzzle.outer
        input = ""
        feedback = nil
        validCount = valid.count
        maxScore = valid.reduce(0) { $0 + SpellingBeeScoring.points(for: $1, puzzle: puzzle) }
        let validSet = Set(valid)
        found = loadFound(for: puzzle).filter { validSet.contains($0) || Self.isAccepted(dictionary.check($0, puzzle: puzzle, found: [], isKnown: { _ in false })) }
        phase = .ready
    }

    private func loadFound(for puzzle: SpellingBeePuzzle) -> [String] {
        guard let data = GameScores.data(Self.gameID, Self.storageName(for: puzzle), defaults: defaults) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    private func persist() {
        guard let puzzle else { return }
        GameScores.set(try? JSONEncoder().encode(found), Self.gameID, Self.storageName(for: puzzle), defaults: defaults)
    }

    private func show(_ text: String, _ tone: Feedback.Tone, suffix: String = "") {
        let item = Feedback(text: text + suffix, tone: tone)
        feedback = item
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            if self?.feedback?.id == item.id { self?.feedback = nil }
        }
    }
}
