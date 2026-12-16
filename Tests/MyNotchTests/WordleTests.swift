import Foundation
import Testing
@testable import MyNotch

struct WordleTests {
    private func score(_ guess: String, _ answer: String) -> String {
        WordleScoring.score(guess: guess, answer: answer).map {
            switch $0 {
            case .correct: "G"
            case .present: "Y"
            case .absent: "-"
            }
        }.joined()
    }

    @Test func exactMatchIsAllCorrect() {
        #expect(score("crane", "crane") == "GGGGG")
    }

    @Test func duplicateGuessLetterOnlyMarkedAsOftenAsInAnswer() {
        #expect(score("geese", "eagle") == "YY--G")
        #expect(score("speed", "abide") == "--Y-Y")
        #expect(score("llama", "label") == "GYY--")
    }

    @Test func correctPositionTakesPriorityOverPresent() {
        #expect(score("eerie", "there") == "Y-Y-G")
        #expect(score("allee", "eagle") == "YY-YG")
    }

    @Test func singleAnswerLetterIsClaimedByExactMatchFirst() {
        #expect(score("sssss", "sheds") == "G---G")
        #expect(score("abbey", "babes") == "YYGG-")
    }

    @Test func dailyAnswerIsStableForADate() {
        let words = WordleWords(answers: WordleWords.fallbackAnswers)
        let again = WordleWords(answers: WordleWords.fallbackAnswers.reversed())
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let day = WordleDaily.dayNumber(for: date)
        #expect(words.dailyAnswer(dayNumber: day) == again.dailyAnswer(dayNumber: day))
        #expect(words.dailyAnswer(dayNumber: day) == words.dailyAnswer(dayNumber: day))
    }

    @Test func dayNumberIgnoresTimeOfDay() {
        let calendar = Calendar(identifier: .gregorian)
        let morning = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 0, minute: 5))!
        let night = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 23, minute: 55))!
        let next = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 0, minute: 5))!
        #expect(WordleDaily.dayNumber(for: morning, calendar: calendar) == WordleDaily.dayNumber(for: night, calendar: calendar))
        #expect(WordleDaily.dayNumber(for: next, calendar: calendar) == WordleDaily.dayNumber(for: morning, calendar: calendar) + 1)
    }

    @Test func dailyAnswersCycleThroughEveryWord() {
        let words = WordleWords(answers: WordleWords.fallbackAnswers)
        let seen = Set((0..<words.answers.count).map { words.dailyAnswer(dayNumber: $0) })
        #expect(seen == Set(words.answers))
        #expect(words.dailyAnswer(dayNumber: 5) == words.dailyAnswer(dayNumber: 5 + words.answers.count))
    }

    @Test func gameWinsAndRejectsUnknownWords() {
        var game = WordleGame(mode: .random, dayNumber: 0, answer: "apple")
        "zzzzz".forEach { game.type($0) }
        #expect(game.submit(isValid: { $0 == "apple" }) == .unknownWord)
        #expect(game.guesses.isEmpty)
        for _ in 0..<5 { game.deleteLast() }
        "apple".forEach { game.type($0) }
        #expect(game.submit(isValid: { _ in true }) == .won)
        #expect(game.status == .won)
    }

    @Test func gameLosesAfterSixGuesses() {
        var game = WordleGame(mode: .random, dayNumber: 0, answer: "apple")
        var result = WordleGame.SubmitResult.ignored
        for _ in 0..<6 {
            "crane".forEach { game.type($0) }
            result = game.submit(isValid: { _ in true })
        }
        #expect(result == .lost)
        #expect(game.status == .lost)
    }

    @Test func keyboardKeepsBestStateForEachLetter() {
        var game = WordleGame(mode: .random, dayNumber: 0, answer: "apple")
        for guess in ["pools", "apple"] {
            guess.forEach { game.type($0) }
            _ = game.submit(isValid: { _ in true })
        }
        let states = game.keyboardStates()
        #expect(states["p"] == .correct)
        #expect(states["s"] == .absent)
    }

    @Test func streakContinuesOnConsecutiveDaysAndResetsOnLoss() {
        var stats = WordleStats()
        stats.record(won: true, guessCount: 3, dayNumber: 100)
        stats.record(won: true, guessCount: 4, dayNumber: 101)
        #expect(stats.streak == 2)
        #expect(stats.maxStreak == 2)
        #expect(stats.distribution[2] == 1 && stats.distribution[3] == 1)
        #expect(stats.currentStreak(today: 103) == 0)
        stats.record(won: false, guessCount: 6, dayNumber: 102)
        #expect(stats.streak == 0)
        #expect(stats.played == 3 && stats.wins == 2)
        #expect(stats.winPercent == 67)
    }

    @Test func bundledAnswersAreWellFormedWhenPresent() {
        let words = WordleWords.loadBundled()
        #expect(words.answers.allSatisfy(WordleWords.isWellFormed))
        #expect(!words.answers.isEmpty)
    }
}
