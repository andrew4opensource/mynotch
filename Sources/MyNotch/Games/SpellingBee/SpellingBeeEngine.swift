import Foundation

struct SpellingBeePuzzle: Hashable, Sendable {
    let center: Character
    let outer: [Character]

    init(center: Character, outer: [Character]) {
        self.center = center
        self.outer = outer
    }

    init?(id: String) {
        let letters = Array(id)
        guard letters.count == 7, Set(letters).count == 7, letters.allSatisfy({ $0 >= "a" && $0 <= "z" }) else { return nil }
        self.init(center: letters[0], outer: Array(letters.dropFirst()))
    }

    var id: String { String(center) + String(outer.sorted()) }
    var letters: [Character] { [center] + outer }

    var mask: UInt32 { letters.reduce(0) { $0 | SpellingBeeDictionary.bit($1) } }
    var centerMask: UInt32 { SpellingBeeDictionary.bit(center) }

    func shuffled<G: RandomNumberGenerator>(using generator: inout G) -> [Character] {
        outer.shuffled(using: &generator)
    }
}

enum SpellingBeeScoring {
    static let minimumLength = 4
    static let pangramBonus = 7

    static func points(for word: String, puzzle: SpellingBeePuzzle) -> Int {
        guard word.count >= minimumLength else { return 0 }
        let base = word.count == minimumLength ? 1 : word.count
        return base + (isPangram(word, puzzle: puzzle) ? pangramBonus : 0)
    }

    static func isPangram(_ word: String, puzzle: SpellingBeePuzzle) -> Bool {
        SpellingBeeDictionary.mask(of: word) == puzzle.mask
    }

    struct Rank: Equatable, Sendable {
        let name: String
        let threshold: Double
    }

    static let ranks: [Rank] = [
        Rank(name: "Beginner", threshold: 0),
        Rank(name: "Good Start", threshold: 0.02),
        Rank(name: "Moving Up", threshold: 0.05),
        Rank(name: "Good", threshold: 0.08),
        Rank(name: "Solid", threshold: 0.15),
        Rank(name: "Nice", threshold: 0.25),
        Rank(name: "Great", threshold: 0.40),
        Rank(name: "Amazing", threshold: 0.50),
        Rank(name: "Genius", threshold: 0.70),
        Rank(name: "Queen Bee", threshold: 1.0)
    ]

    static func rank(score: Int, maxScore: Int) -> Rank {
        guard maxScore > 0 else { return ranks[0] }
        let fraction = Double(score) / Double(maxScore)
        return ranks.last { fraction >= $0.threshold - 1e-9 } ?? ranks[0]
    }

    static func nextRank(after rank: Rank) -> Rank? {
        guard let index = ranks.firstIndex(of: rank), index + 1 < ranks.count else { return nil }
        return ranks[index + 1]
    }
}

enum SpellingBeeWordResult: Equatable, Sendable {
    case accepted(points: Int, isPangram: Bool)
    case tooShort
    case missingCenter
    case badLetters
    case notInList
    case alreadyFound
}

struct SpellingBeeSeed: Equatable, Sendable {
    let letters: String
    let centers: [Character]
}

struct SpellingBeeDictionary: Sendable {
    struct Entry: Sendable {
        let word: String
        let mask: UInt32
    }

    static let minimumWords = 20
    static let maximumScore = 400

    let entries: [Entry]
    let words: Set<String>
    var extra: Set<String> = []
    let seeds: [SpellingBeeSeed]

    init(words rawWords: [String], seeds: [SpellingBeeSeed]? = nil) {
        var seen = Set<String>()
        var entries: [Entry] = []
        for raw in rawWords {
            let word = raw.lowercased()
            guard word.count >= SpellingBeeScoring.minimumLength, !seen.contains(word) else { continue }
            let mask = Self.mask(of: word)
            guard mask != 0, word.allSatisfy({ $0 >= "a" && $0 <= "z" }), mask.nonzeroBitCount <= 7 else { continue }
            seen.insert(word)
            entries.append(Entry(word: word, mask: mask))
        }
        self.entries = entries
        self.words = seen
        self.seeds = seeds ?? Self.deriveSeeds(from: entries)
    }

    static func load(wordsURL: URL, pangramsURL: URL?) throws -> SpellingBeeDictionary {
        let words = try String(contentsOf: wordsURL, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
        var seeds: [SpellingBeeSeed]?
        if let pangramsURL, let text = try? String(contentsOf: pangramsURL, encoding: .utf8) {
            let parsed = text.split(whereSeparator: \.isNewline).compactMap(parseSeed)
            seeds = parsed.isEmpty ? nil : parsed
        }
        return SpellingBeeDictionary(words: words, seeds: seeds)
    }

    static func parseSeed<S: StringProtocol>(_ line: S) -> SpellingBeeSeed? {
        let parts = line.split(separator: " ")
        guard parts.count == 2, parts[0].count == 7, Set(parts[0]).count == 7 else { return nil }
        let letters = String(parts[0])
        let centers = parts[1].filter { letters.contains($0) }
        return centers.isEmpty ? nil : SpellingBeeSeed(letters: letters, centers: Array(centers))
    }

    static func bit(_ letter: Character) -> UInt32 {
        guard let ascii = letter.asciiValue, ascii >= 97, ascii <= 122 else { return 0 }
        return 1 << UInt32(ascii - 97)
    }

    static func mask(of word: String) -> UInt32 {
        word.reduce(0) { $0 | bit($1) }
    }

    func validWords(for puzzle: SpellingBeePuzzle) -> [String] {
        let mask = puzzle.mask
        let center = puzzle.centerMask
        return entries.filter { $0.mask & ~mask == 0 && $0.mask & center != 0 }.map(\.word)
    }

    func maxScore(for puzzle: SpellingBeePuzzle) -> Int {
        validWords(for: puzzle).reduce(0) { $0 + SpellingBeeScoring.points(for: $1, puzzle: puzzle) }
    }

    func isFair(_ puzzle: SpellingBeePuzzle) -> Bool {
        let valid = validWords(for: puzzle)
        guard valid.count >= Self.minimumWords else { return false }
        return valid.reduce(0) { $0 + SpellingBeeScoring.points(for: $1, puzzle: puzzle) } <= Self.maximumScore
    }

    func check(
        _ rawWord: String,
        puzzle: SpellingBeePuzzle,
        found: Set<String>,
        isKnown: (String) -> Bool = { _ in false }
    ) -> SpellingBeeWordResult {
        let word = rawWord.lowercased()
        let mask = Self.mask(of: word)
        guard word.allSatisfy({ $0 >= "a" && $0 <= "z" }), mask & ~puzzle.mask == 0 else { return .badLetters }
        guard word.count >= SpellingBeeScoring.minimumLength else { return .tooShort }
        guard mask & puzzle.centerMask != 0 else { return .missingCenter }
        guard words.contains(word) || extra.contains(word) || isKnown(word) else { return .notInList }
        guard !found.contains(word) else { return .alreadyFound }
        return .accepted(
            points: SpellingBeeScoring.points(for: word, puzzle: puzzle),
            isPangram: mask == puzzle.mask
        )
    }

    private static func deriveSeeds(from entries: [Entry]) -> [SpellingBeeSeed] {
        let sKey = bit("s")
        var letterSets = Set<UInt32>()
        for entry in entries where entry.mask.nonzeroBitCount == 7 && entry.mask & sKey == 0 {
            letterSets.insert(entry.mask)
        }
        let dictionary = SpellingBeeDictionary(entries: entries, seeds: [])
        var seeds: [SpellingBeeSeed] = []
        for set in letterSets.sorted() {
            let letters = (0..<26).filter { set & (1 << UInt32($0)) != 0 }.map { Character(UnicodeScalar(UInt8(97 + $0))) }
            let good = letters.filter { center in
                dictionary.isFair(SpellingBeePuzzle(center: center, outer: letters.filter { $0 != center }))
            }
            if !good.isEmpty { seeds.append(SpellingBeeSeed(letters: String(letters), centers: good)) }
        }
        return seeds
    }

    private init(entries: [Entry], seeds: [SpellingBeeSeed]) {
        self.entries = entries
        self.words = Set(entries.map(\.word))
        self.seeds = seeds
    }
}

struct BeeSplitMix64: RandomNumberGenerator {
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

enum SpellingBeePuzzleFactory {
    static func dailySeed(for date: Date, calendar: Calendar = .current) -> UInt64 {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return UInt64((parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0))
    }

    static func daily(for date: Date, calendar: Calendar = .current, dictionary: SpellingBeeDictionary) -> SpellingBeePuzzle? {
        var generator = BeeSplitMix64(seed: dailySeed(for: date, calendar: calendar) &* 0x2545_F491_4F6C_DD1D)
        return puzzle(using: &generator, dictionary: dictionary)
    }

    static func random(dictionary: SpellingBeeDictionary) -> SpellingBeePuzzle? {
        var generator = SystemRandomNumberGenerator()
        return puzzle(using: &generator, dictionary: dictionary)
    }

    static func puzzle<G: RandomNumberGenerator>(using generator: inout G, dictionary: SpellingBeeDictionary) -> SpellingBeePuzzle? {
        let seeds = dictionary.seeds
        guard !seeds.isEmpty else { return nil }
        let start = Int(generator.next() % UInt64(seeds.count))
        let centerPick = generator.next()
        let order = BeeSplitMix64(seed: generator.next())
        for offset in 0..<seeds.count {
            let seed = seeds[(start + offset) % seeds.count]
            let center = seed.centers[Int(centerPick % UInt64(seed.centers.count))]
            var shuffler = order
            let outer = seed.letters.filter { $0 != center }.shuffled(using: &shuffler)
            let puzzle = SpellingBeePuzzle(center: center, outer: outer)
            if dictionary.isFair(puzzle) { return puzzle }
        }
        return nil
    }
}
