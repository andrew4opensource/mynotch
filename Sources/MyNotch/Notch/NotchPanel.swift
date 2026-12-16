import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // A menu bar app has no Edit menu, which is where these key equivalents normally come from.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: String? = switch (modifiers, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "x"): "cut:"
        case (.command, "c"): "copy:"
        case (.command, "v"): "paste:"
        case (.command, "a"): "selectAll:"
        case (.command, "z"): "undo:"
        case ([.command, .shift], "z"): "redo:"
        default: nil
        }
        guard let action else { return false }
        return firstResponder?.tryToPerform(Selector(action), with: nil) ?? false
    }

    // AppKit otherwise pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
