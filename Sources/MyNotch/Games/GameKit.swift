import AppKit
import SwiftUI

enum GameKey: Equatable {
    case left, right, up, down, space, escape, returnKey, delete
    case character(Character)

    init?(_ event: NSEvent) {
        switch event.keyCode {
        case 123: self = .left
        case 124: self = .right
        case 126: self = .up
        case 125: self = .down
        case 49: self = .space
        case 53: self = .escape
        case 36, 76: self = .returnKey
        case 51: self = .delete
        default:
            guard let first = event.charactersIgnoringModifiers?.lowercased().first, first.isLetter else { return nil }
            self = .character(first)
        }
    }
}

struct GameKeyCatcher: NSViewRepresentable {
    var onKeyDown: (GameKey, _ isRepeat: Bool) -> Void = { _, _ in }
    var onKeyUp: (GameKey) -> Void = { _ in }

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.onKeyDown = onKeyDown
        view.onKeyUp = onKeyUp
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.onKeyDown = onKeyDown
        view.onKeyUp = onKeyUp
    }

    final class KeyView: NSView {
        var onKeyDown: (GameKey, Bool) -> Void = { _, _ in }
        var onKeyUp: (GameKey) -> Void = { _ in }

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window.makeKey()
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            guard let key = GameKey(event) else { return }
            onKeyDown(key, event.isARepeat)
        }

        override func keyUp(with event: NSEvent) {
            guard let key = GameKey(event) else { return }
            onKeyUp(key)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
        }
    }
}

enum SystemSpellCheck {
    @MainActor
    static func isWord(_ word: String) -> Bool {
        guard word.count >= 2, word.allSatisfy({ $0.isLetter && $0.isASCII }) else { return false }
        let range = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        return range.location == NSNotFound
    }
}

enum GameScores {
    private static func key(_ game: String, _ name: String) -> String { "game.\(game).\(name)" }

    static func int(_ game: String, _ name: String, defaults: UserDefaults = .standard) -> Int {
        defaults.integer(forKey: key(game, name))
    }

    static func set(_ value: Int, _ game: String, _ name: String, defaults: UserDefaults = .standard) {
        defaults.set(value, forKey: key(game, name))
    }

    static func data(_ game: String, _ name: String, defaults: UserDefaults = .standard) -> Data? {
        defaults.data(forKey: key(game, name))
    }

    static func set(_ value: Data?, _ game: String, _ name: String, defaults: UserDefaults = .standard) {
        defaults.set(value, forKey: key(game, name))
    }
}

enum GameID: String, CaseIterable, Identifiable {
    case wordle, spellingBee, dino, tetris, snake, flappy, game2048, minesweeper, pong

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wordle: "Wordle"
        case .spellingBee: "Spelling Bee"
        case .dino: "Dino"
        case .tetris: "Tetris"
        case .snake: "Snake"
        case .flappy: "Flappy"
        case .game2048: "2048"
        case .minesweeper: "Minesweeper"
        case .pong: "Pong"
        }
    }

    var subtitle: String {
        switch self {
        case .wordle: "Guess the word"
        case .spellingBee: "Find the words"
        case .dino: "Jump the cacti"
        case .tetris: "Sideways blocks"
        case .snake: "Eat and grow"
        case .flappy: "Tap to flap"
        case .game2048: "Merge tiles"
        case .minesweeper: "Clear the field"
        case .pong: "Beat the CPU"
        }
    }

    var symbol: String {
        switch self {
        case .wordle: "textformat.abc"
        case .spellingBee: "hexagon.fill"
        case .dino: "figure.run"
        case .tetris: "square.grid.3x3.fill"
        case .snake: "scribble.variable"
        case .flappy: "bird.fill"
        case .game2048: "square.grid.2x2.fill"
        case .minesweeper: "flag.fill"
        case .pong: "circle.lefthalf.filled"
        }
    }
}
