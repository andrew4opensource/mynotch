import Carbon.HIToolbox

struct HotKey: Equatable, Sendable {
    var id: UInt32
    var keyCode: Int
    var key: String
}

// Carbon hot keys work without the Accessibility permission that NSEvent key monitors require.
@MainActor
final class HotKeyCenter {
    nonisolated static let toggle = HotKey(id: 1, keyCode: kVK_ANSI_N, key: "N")
    nonisolated static let allow = HotKey(id: 2, keyCode: kVK_ANSI_Y, key: "Y")
    nonisolated static let deny = HotKey(id: 3, keyCode: kVK_ANSI_D, key: "D")
    nonisolated static let playPause = HotKey(id: 4, keyCode: kVK_Space, key: "Space")
    nonisolated static let faster = HotKey(id: 5, keyCode: kVK_UpArrow, key: "↑")
    nonisolated static let slower = HotKey(id: 6, keyCode: kVK_DownArrow, key: "↓")
    nonisolated static let lineBack = HotKey(id: 7, keyCode: kVK_LeftArrow, key: "←")
    nonisolated static let lineForward = HotKey(id: 8, keyCode: kVK_RightArrow, key: "→")
    nonisolated static let record = HotKey(id: 9, keyCode: kVK_ANSI_R, key: "R")
    nonisolated static let screenRecord = HotKey(id: 10, keyCode: kVK_ANSI_S, key: "S")

    private var actions: [UInt32: () -> Void] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    @discardableResult
    func register(_ key: HotKey, action: @escaping () -> Void) -> Bool {
        guard installHandler() else { return false }
        unregister(key)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(key.keyCode),
            UInt32(controlKey | optionKey),
            EventHotKeyID(signature: OSType(0x4D4E_5448), id: key.id),
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else { return false }
        references[key.id] = reference
        actions[key.id] = action
        return true
    }

    func unregister(_ key: HotKey) {
        if let reference = references.removeValue(forKey: key.id) {
            UnregisterEventHotKey(reference)
        }
        actions[key.id] = nil
    }

    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData else { return noErr }
                var pressed = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
                )
                let id = pressed.id
                let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated { center.actions[id]?() }
                return noErr
            },
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
        return status == noErr
    }
}
