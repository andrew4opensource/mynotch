import Foundation
import Observation

@MainActor
@Observable
final class NotesStore {
    private static let key = "scratchpadText"

    var text: String {
        didSet {
            if text != oldValue { defaults.set(text, forKey: Self.key) }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        text = defaults.string(forKey: Self.key) ?? ""
    }
}
