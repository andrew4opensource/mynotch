import CoreGraphics
import Testing
@testable import MyNotch

struct NotchLayoutTests {
    private let notched = DisplayMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 32,
        auxiliaryLeftWidth: 663,
        auxiliaryRightWidth: 663,
        menuBarHeight: 32
    )

    private let external = DisplayMetrics(
        frame: CGRect(x: 1512, y: 0, width: 800, height: 600),
        safeAreaTop: 0,
        auxiliaryLeftWidth: 0,
        auxiliaryRightWidth: 0,
        menuBarHeight: 24
    )

    @Test func closedFrameMatchesHardwareNotch() {
        let geometry = NotchGeometry(display: notched)
        #expect(geometry.hasNotch)
        #expect(geometry.closedFrame == CGRect(x: 663, y: 950, width: 186, height: 32))
        #expect(geometry.openFrame.maxY == 982)
        #expect(geometry.openFrame.midX == 756)
        #expect(geometry.headerHeight == 32)
    }

    @Test func notchlessDisplayGetsFloatingPillThatFits() {
        let geometry = NotchGeometry(display: external)
        #expect(!geometry.hasNotch)
        #expect(geometry.closedFrame.maxY == 600 - NotchGeometry.pillTopInset)
        #expect(geometry.openFrame.width == 760)
        #expect(geometry.openFrame.minX == 1532)
    }

    @Test func pointerPinnedToTopEdgeCountsAsHover() {
        let geometry = NotchGeometry(display: notched)
        #expect(geometry.isInClosedZone(CGPoint(x: 756, y: 982)))
        #expect(!geometry.isInClosedZone(CGPoint(x: 600, y: 982)))
    }

    @Test func displaySelectionPrefersChosenThenNotch() {
        let displays = [
            DisplayCandidate(id: "external", hasNotch: false, isMain: true),
            DisplayCandidate(id: "builtin", hasNotch: true, isMain: false),
        ]
        #expect(DisplaySelection.targets(among: displays, showOnAll: false, preferredID: nil) == ["builtin"])
        #expect(DisplaySelection.targets(among: displays, showOnAll: false, preferredID: "external") == ["external"])
        #expect(DisplaySelection.targets(among: displays, showOnAll: false, preferredID: "gone") == ["builtin"])
        #expect(DisplaySelection.targets(among: displays, showOnAll: true, preferredID: nil) == ["external", "builtin"])
        #expect(DisplaySelection.targets(among: [], showOnAll: false, preferredID: nil) == [])
    }
}
