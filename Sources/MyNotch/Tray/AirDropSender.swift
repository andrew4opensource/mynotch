import AppKit

@MainActor
final class AirDropSender: NSObject, NSSharingServiceDelegate {
    static let icon = NSSharingService(named: .sendViaAirDrop)?.image

    private var pending: [NSSharingService: () -> Void] = [:]

    func send(_ urls: [URL], finished: @escaping () -> Void) {
        guard !urls.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: urls) else {
            NSSound.beep()
            finished()
            return
        }
        service.delegate = self
        pending[service] = finished
        // A menu bar app is not active on its own, and the AirDrop window can open behind other apps.
        NSApp.activate()
        service.perform(withItems: urls)
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish(sharingService)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        finish(sharingService)
    }

    private func finish(_ service: NSSharingService) {
        pending.removeValue(forKey: service)?()
    }
}
