import Foundation

enum WordleLetterState: Int, Comparable, Codable, Sendable {
    case absent, present, correct

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum WordleScoring {
    static func score(guess: String, answer: String) -> [WordleLetterState] {
        let guess = Array(guess)
        let answer = Array(answer)
        var result = [WordleLetterState](repeating: .absent, count: guess.count)
        var remaining: [Character: Int] = [:]
        for index in guess.indices {
            if index < answer.count, guess[index] == answer[index] {
                result[index] = .correct
            } else if index < answer.count {
                remaining[answer[index], default: 0] += 1
            }
        }
        for index in guess.indices where result[index] != .correct {
            if let count = remaining[guess[index]], count > 0 {
                result[index] = .present
                remaining[guess[index]] = count - 1
            }
        }
        return result
    }
}

struct WordleWords: Sendable {
    static let fallbackAnswers = [
        "about", "above", "actor", "adult", "after", "agree", "alarm", "apple", "beach", "brain",
        "bread", "chair", "clean", "cloud", "dance", "dream", "earth", "flame", "ghost", "grape",
        "happy", "house", "light", "money", "music", "night", "ocean", "paper", "plant", "river",
        "smile", "stone", "table", "tiger", "water", "world",
    ]

    let answers: [String]
    let extra: Set<String>
    private let answerSet: Set<String>
    private let dailyOrder: [String]

    init(answers: [String], extra: Set<String> = []) {
        let cleaned = Array(Set(answers.filter(Self.isWellFormed))).sorted()
        let list = cleaned.isEmpty ? Self.fallbackAnswers : cleaned
        self.answers = list
        self.answerSet = Set(list)
        self.extra = extra
        self.dailyOrder = list.sorted { lhs, rhs in
            let (a, b) = (Self.hash(lhs), Self.hash(rhs))
            return a == b ? lhs < rhs : a < b
        }
    }

    func withExtra(_ extra: Set<String>) -> WordleWords {
        WordleWords(answers: answers, extra: extra)
    }

    func isValid(_ word: String) -> Bool {
        answerSet.contains(word) || extra.contains(word)
    }

    func dailyAnswer(dayNumber: Int) -> String {
        let count = dailyOrder.count
        return dailyOrder[((dayNumber % count) + count) % count]
    }

    func randomAnswer(excluding word: String? = nil) -> String {
        let pool = answers.filter { $0 != word }
        return pool.randomElement() ?? answers[0]
    }

    static func isWellFormed(_ word: String) -> Bool {
        word.utf8.count == 5 && word.utf8.allSatisfy { $0 >= 97 && $0 <= 122 }
    }

    static func hash(_ word: String) -> UInt64 {
        var value: UInt64 = 14695981039346656037
        for byte in word.utf8 {
            value = (value ^ UInt64(byte)) &* 1099511628211
        }
        return value
    }

    static func parse(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter(isWellFormed)
    }

    static func loadBundledAnswers(bundle: Bundle = .main) -> [String] {
        guard let url = bundle.url(forResource: "answers", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }

    static func loadSystemWords(path: String = "/usr/share/dict/words") -> Set<String> {
        guard let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else { return [] }
        return Set(parse(text))
    }

    static func loadBundledGuesses(bundle: Bundle = .main) -> Set<String> {
        guard let url = bundle.url(forResource: "guesses", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Set(parse(text))
    }

    static func loadBundled(bundle: Bundle = .main) -> WordleWords {
        WordleWords(answers: loadBundledAnswers(bundle: bundle), extra: loadBundledGuesses(bundle: bundle))
    }
}

enum WordleDaily {
    static func dayNumber(for date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        guard let normalized = utc.date(from: parts) else { return 0 }
        return Int((normalized.timeIntervalSince1970 / 86400).rounded(.down))
    }
}

struct WordleGame: Codable, Equatable, Sendable {
    enum Mode: String, Codable, Sendable { case daily, random }
    enum Status: String, Codable, Sendable { case playing, won, lost }
    enum SubmitResult: Equatable, Sendable { case ignored, incomplete, unknownWord, accepted, won, lost }

    static let length = 5
    static let maxGuesses = 6

    var mode: Mode
    var dayNumber: Int
    var answer: String
    var guesses: [String] = []
    var current = ""
    var status: Status = .playing

    var isFinished: Bool { status != .playing }

    mutating func type(_ letter: Character) {
        guard status == .playing, current.count < Self.length, letter.isASCII, letter.isLetter else { return }
        current.append(Character(letter.lowercased()))
    }

    mutating func deleteLast() {
        guard status == .playing, !current.isEmpty else { return }
        current.removeLast()
    }

    mutating func submit(isValid: (String) -> Bool) -> SubmitResult {
        guard status == .playing else { return .ignored }
        guard current.count == Self.length else { return .incomplete }
        guard isValid(current) else { return .unknownWord }
        guesses.append(current)
        current = ""
        if guesses.last == answer {
            status = .won
            return .won
        }
        if guesses.count >= Self.maxGuesses {
            status = .lost
            return .lost
        }
        return .accepted
    }

    func scores(forRow row: Int) -> [WordleLetterState] {
        WordleScoring.score(guess: guesses[row], answer: answer)
    }

    func keyboardStates() -> [Character: WordleLetterState] {
        var states: [Character: WordleLetterState] = [:]
        for row in guesses.indices {
            for (letter, state) in zip(guesses[row], scores(forRow: row)) {
                states[letter] = max(states[letter] ?? .absent, state)
            }
        }
        return states
    }
}

struct WordleStats: Codable, Equatable, Sendable {
    var played = 0
    var wins = 0
    var streak = 0
    var maxStreak = 0
    var distribution = [Int](repeating: 0, count: WordleGame.maxGuesses)
    var lastWinDay: Int?
    var lastPlayedDay: Int?

    var winPercent: Int { played == 0 ? 0 : Int((Double(wins) / Double(played) * 100).rounded()) }

    func currentStreak(today: Int) -> Int {
        guard let lastWinDay, lastWinDay >= today - 1 else { return 0 }
        return streak
    }

    mutating func record(won: Bool, guessCount: Int, dayNumber: Int) {
        guard lastPlayedDay != dayNumber else { return }
        lastPlayedDay = dayNumber
        played += 1
        guard won else {
            streak = 0
            return
        }
        wins += 1
        streak = lastWinDay == dayNumber - 1 ? streak + 1 : 1
        lastWinDay = dayNumber
        maxStreak = max(maxStreak, streak)
        if (1...distribution.count).contains(guessCount) {
            distribution[guessCount - 1] += 1
        }
    }
}
