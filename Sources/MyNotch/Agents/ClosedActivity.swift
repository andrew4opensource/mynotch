// Declared lowest priority first, following the order in SPEC.md.
enum ClosedActivity: Int, Comparable {
    case music, agentWorking, conversion, recording, timeSensitive, agentApproval

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    static func agent(_ state: AgentState) -> ClosedActivity? {
        switch state {
        case .needsApproval, .waiting: .agentApproval
        case .working: .agentWorking
        case .idle: nil
        }
    }

    static func meeting(isStartingSoon: Bool) -> ClosedActivity? {
        isStartingSoon ? .timeSensitive : nil
    }

    static func timer(isEnding: Bool) -> ClosedActivity? {
        isEnding ? .timeSensitive : nil
    }

    static func conversion(isBusy: Bool, hasNotice: Bool) -> ClosedActivity? {
        isBusy || hasNotice ? .conversion : nil
    }

    static func voice(isRecording: Bool) -> ClosedActivity? {
        isRecording ? .recording : nil
    }

    static func music(isPlaying: Bool) -> ClosedActivity? {
        isPlaying ? .music : nil
    }

    static func shown(among active: [ClosedActivity?]) -> ClosedActivity? {
        active.compactMap { $0 }.max()
    }
}
