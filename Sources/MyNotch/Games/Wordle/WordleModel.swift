import Foundation
import Observation

@MainActor
@Observable
final class WordleModel {
    static let gameID = "wordle"

    private(set) var game: WordleGame
    private(set) var stats: WordleStats
    private(set) var words: WordleWords
    private(set) var message: String?
    private(set) var shakeCount = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var messageTask: Task<Void, Never>?
    @ObservationIgnored private var loadedSystemWords = false

    init(
        words: WordleWords = .loadBundled(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.words = words
        self.defaults = defaults
        self.now = now
        self.stats = Self.load(WordleStats.self, "stats", defaults) ?? WordleStats()
        self.game = WordleGame(mode: .daily, dayNumber: 0, answer: words.answers[0])
        self.game = initialGame()
    }

    var today: Int { WordleDaily.dayNumber(for: now()) }
    var currentStreak: Int { stats.currentStreak(today: today) }
    var keyboardStates: [Character: WordleLetterState] { game.keyboardStates() }

    var dailyFinished: Bool {
        guard let saved = Self.load(WordleGame.self, "daily", defaults) else { return false }
        return saved.dayNumber == today && saved.isFinished
    }

    func loadSystemWordsIfNeeded() {
        guard !loadedSystemWords else { return }
        loadedSystemWords = true
        Task.detached(priority: .utility) {
            let extra = WordleWords.loadSystemWords().union(WordleWords.loadBundledGuesses())
            await MainActor.run { [weak self] in
                guard let self, !extra.isEmpty else { return }
                self.words = self.words.withExtra(extra)
            }
        }
    }

    func press(_ key: GameKey) {
        refreshDayIfNeeded()
        switch key {
        case .character(let letter): game.type(letter); persist()
        case .delete: game.deleteLast(); persist()
        case .returnKey: submit()
        default: break
        }
    }

    func submit() {
        switch game.submit(isValid: { [words] in words.isValid($0) || SystemSpellCheck.isWord($0) }) {
        case .ignored: break
        case .incomplete:
            flash("Not enough letters")
            shakeCount += 1
        case .unknownWord:
            flash("Not in word list")
            shakeCount += 1
        case .accepted:
            persist()
        case .won:
            finish(won: true)
            let praise = ["Genius", "Magnificent", "Impressive", "Splendid", "Great", "Phew"]
            flash(praise[min(game.guesses.count, praise.count) - 1], duration: 4)
        case .lost:
            finish(won: false)
            flash(game.answer.uppercased(), duration: 0)
        }
    }

    func startRandom() {
        let previous = game.mode == .random ? game.answer : nil
        game = WordleGame(mode: .random, dayNumber: 0, answer: words.randomAnswer(excluding: previous))
        clearMessage()
        persist()
    }

    func returnToDaily() {
        guard game.mode == .random else { return }
        persist()
        game = dailyGame()
        clearMessage()
        persist()
    }

    private func finish(won: Bool) {
        if game.mode == .daily {
            stats.record(won: won, guessCount: game.guesses.count, dayNumber: game.dayNumber)
            Self.save(stats, "stats", defaults)
        }
        persist()
    }

    private func refreshDayIfNeeded() {
        guard game.mode == .daily, game.dayNumber != today else { return }
        game = dailyGame()
        clearMessage()
    }

    private func initialGame() -> WordleGame {
        if defaults.string(forKey: "game.wordle.mode") == WordleGame.Mode.random.rawValue,
           let saved = Self.load(WordleGame.self, "random", defaults),
           !saved.isFinished, WordleWords.isWellFormed(saved.answer) {
            return saved
        }
        return dailyGame()
    }

    private func dailyGame() -> WordleGame {
        if let saved = Self.load(WordleGame.self, "daily", defaults), saved.dayNumber == today,
           saved.answer == words.dailyAnswer(dayNumber: today) {
            return saved
        }
        return WordleGame(mode: .daily, dayNumber: today, answer: words.dailyAnswer(dayNumber: today))
    }

    private func persist() {
        Self.save(game, game.mode.rawValue, defaults)
        defaults.set(game.mode.rawValue, forKey: "game.wordle.mode")
    }

    private func flash(_ text: String, duration: Double = 1.4) {
        messageTask?.cancel()
        message = text
        guard duration > 0 else { return }
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }

    private func clearMessage() {
        messageTask?.cancel()
        message = nil
    }

    private static func load<T: Decodable>(_ type: T.Type, _ name: String, _ defaults: UserDefaults) -> T? {
        GameScores.data(gameID, name, defaults: defaults).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T, _ name: String, _ defaults: UserDefaults) {
        GameScores.set(try? JSONEncoder().encode(value), gameID, name, defaults: defaults)
    }
}
