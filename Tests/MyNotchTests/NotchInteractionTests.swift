import Testing
@testable import MyNotch

struct NotchInteractionTests {
    private let onNotch = NotchInteraction.Event.pointer(inClosedZone: true, inOpenZone: true, isDraggingContent: false)
    private let inPanel = NotchInteraction.Event.pointer(inClosedZone: false, inOpenZone: true, isDraggingContent: false)
    private let away = NotchInteraction.Event.pointer(inClosedZone: false, inOpenZone: false, isDraggingContent: false)

    @Test func hoverOpensAfterDelay() {
        var notch = NotchInteraction()
        #expect(notch.handle(onNotch) == [.scheduleOpen(after: 0.2)])
        #expect(notch.handle(onNotch) == [])
        #expect(notch.handle(.openTimerFired) == [.didOpen])
        #expect(notch.isOpen)
    }

    @Test func leavingBeforeDelayCancels() {
        var notch = NotchInteraction()
        _ = notch.handle(onNotch)
        #expect(notch.handle(away) == [.cancelOpen])
        #expect(notch.handle(.openTimerFired) == [])
        #expect(!notch.isOpen)
    }

    @Test func clickModeIgnoresHover() {
        var notch = NotchInteraction()
        notch.configuration.openOnHover = false
        #expect(notch.handle(onNotch) == [])
        #expect(notch.handle(.click(inClosedZone: true, inOpenZone: true)) == [.didOpen])
    }

    @Test func leavingClosesAfterDelayAndReturningCancels() {
        var notch = NotchInteraction()
        _ = notch.handle(.click(inClosedZone: true, inOpenZone: true))
        #expect(notch.handle(away) == [.scheduleClose(after: NotchInteraction.closeDelay)])
        #expect(notch.handle(inPanel) == [.cancelClose])
        _ = notch.handle(away)
        #expect(notch.handle(.closeTimerFired) == [.didClose])
        #expect(!notch.isOpen)
    }

    @Test func shortcutOpenStaysUntilPointerVisits() {
        var notch = NotchInteraction()
        #expect(notch.handle(.shortcut) == [.didOpen])
        #expect(notch.handle(away) == [])
        _ = notch.handle(inPanel)
        #expect(notch.handle(away) == [.scheduleClose(after: NotchInteraction.closeDelay)])
    }

    @Test func draggingContentOpensTrayImmediately() {
        var notch = NotchInteraction()
        let drag = NotchInteraction.Event.pointer(inClosedZone: true, inOpenZone: true, isDraggingContent: true)
        #expect(notch.handle(drag) == [.didOpen])
        #expect(notch.tab == .tray)
    }

    @Test func heldPanelStaysWhenPointerLeavesButNotOnOutsideClick() {
        var notch = NotchInteraction()
        _ = notch.handle(.click(inClosedZone: true, inOpenZone: true))
        notch.holds = [.notes]
        #expect(notch.handle(away) == [])
        #expect(notch.handle(.click(inClosedZone: false, inOpenZone: false)) == [.didClose])
        #expect(!notch.isHeldOpen)
    }

    @Test func oneFieldLosingFocusKeepsTheOtherHold() {
        var notch = NotchInteraction()
        _ = notch.handle(.click(inClosedZone: true, inOpenZone: true))
        notch.holds = [.notes, .addBookmark]
        notch.holds.remove(.notes)
        #expect(notch.handle(away) == [])
    }

    @Test func filePickerPinsThePanelUntilThePointerReturns() {
        var notch = NotchInteraction()
        _ = notch.handle(.click(inClosedZone: true, inOpenZone: true))
        notch.pins.insert(.dialog)
        #expect(notch.handle(away) == [])
        #expect(notch.handle(.click(inClosedZone: false, inOpenZone: false)) == [])
        notch.releaseDialog()
        #expect(notch.handle(away) == [])
        #expect(notch.isOpen)
        _ = notch.handle(inPanel)
        #expect(notch.handle(away) == [.scheduleClose(after: NotchInteraction.closeDelay)])
    }

    @Test func clickOutsideCloses() {
        var notch = NotchInteraction()
        _ = notch.handle(.shortcut)
        #expect(notch.handle(.click(inClosedZone: false, inOpenZone: false)) == [.didClose])
    }
}
