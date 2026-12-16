struct DisplayCandidate: Equatable {
    var id: String
    var hasNotch: Bool
    var isMain: Bool
}

enum DisplaySelection {
    static func targets(
        among displays: [DisplayCandidate],
        showOnAll: Bool,
        preferredID: String?
    ) -> [String] {
        if showOnAll {
            return displays.map(\.id)
        }
        let chosen = displays.first { $0.id == preferredID }
            ?? displays.first(where: \.hasNotch)
            ?? displays.first(where: \.isMain)
            ?? displays.first
        return chosen.map { [$0.id] } ?? []
    }
}
