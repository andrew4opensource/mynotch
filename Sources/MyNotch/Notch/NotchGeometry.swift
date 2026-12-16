import CoreGraphics

struct DisplayMetrics: Equatable {
    var frame: CGRect
    var safeAreaTop: CGFloat
    var auxiliaryLeftWidth: CGFloat
    var auxiliaryRightWidth: CGFloat
    var menuBarHeight: CGFloat

    var hasNotch: Bool {
        safeAreaTop > 0 && auxiliaryLeftWidth > 0 && auxiliaryRightWidth > 0
    }
}

struct NotchGeometry: Equatable {
    static let preferredOpenWidth: CGFloat = 1000
    static let contentHeight: CGFloat = 158
    static let screenMargin: CGFloat = 20
    static let pillWidth: CGFloat = 190
    static let pillTopInset: CGFloat = 4
    static let wingWidth: CGFloat = 40
    static let lyricRowHeight: CGFloat = 16
    static let lyricsHeight: CGFloat = lyricRowHeight * 3 + 6
    static let lyricsWidth: CGFloat = 380
    static let meetingRowHeight: CGFloat = 22
    static let cardWidth: CGFloat = 460
    static let cardBodyHeight: CGFloat = 168
    static let expandedCardBodyHeight: CGFloat = 380

    let hasNotch: Bool
    let closedFrame: CGRect
    let openFrame: CGRect

    var headerHeight: CGFloat {
        openFrame.height - Self.contentHeight
    }

    init(display: DisplayMetrics) {
        let screen = display.frame
        hasNotch = display.hasNotch

        let closedSize: CGSize
        let closedTop: CGFloat
        let headerHeight: CGFloat
        if display.hasNotch {
            closedSize = CGSize(
                width: screen.width - display.auxiliaryLeftWidth - display.auxiliaryRightWidth,
                height: display.safeAreaTop
            )
            closedTop = screen.maxY
            headerHeight = display.safeAreaTop
        } else {
            let height = max(display.menuBarHeight, 24)
            closedSize = CGSize(width: Self.pillWidth, height: height - Self.pillTopInset)
            closedTop = screen.maxY - Self.pillTopInset
            headerHeight = max(height, 36)
        }

        closedFrame = CGRect(
            x: screen.midX - closedSize.width / 2,
            y: closedTop - closedSize.height,
            width: closedSize.width,
            height: closedSize.height
        )

        let openWidth = min(Self.preferredOpenWidth, screen.width - Self.screenMargin * 2)
        let openHeight = headerHeight + Self.contentHeight
        openFrame = CGRect(
            x: screen.midX - openWidth / 2,
            y: screen.maxY - openHeight,
            width: openWidth,
            height: openHeight
        )
    }

    var activityFrame: CGRect {
        closedFrame.insetBy(dx: -Self.wingWidth, dy: 0)
    }

    var lyricsFrame: CGRect {
        expandedActivityFrame(extraHeight: Self.lyricsHeight)
    }

    var meetingFrame: CGRect {
        expandedActivityFrame(extraHeight: Self.meetingRowHeight)
    }

    private func expandedActivityFrame(extraHeight: CGFloat) -> CGRect {
        let width = max(Self.lyricsWidth, activityFrame.width)
        return CGRect(
            x: closedFrame.midX - width / 2,
            y: closedFrame.minY - extraHeight,
            width: width,
            height: closedFrame.height + extraHeight
        )
    }

    func cardFrame(expanded: Bool) -> CGRect {
        let top = hasNotch ? openFrame.maxY : openFrame.maxY - Self.pillTopInset
        let body = expanded ? Self.expandedCardBodyHeight : Self.cardBodyHeight
        let height = (hasNotch ? closedFrame.height : 0) + body
        let width = max(Self.cardWidth, closedFrame.width + 200)
        return CGRect(x: openFrame.midX - width / 2, y: top - height, width: width, height: height)
    }

    // The pointer pinned to the top edge reports y == maxY, which CGRect.contains excludes.
    static func zone(_ rect: CGRect, contains point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY + 1
    }

    func isInClosedZone(_ point: CGPoint) -> Bool {
        Self.zone(closedFrame, contains: point)
    }

    func isInOpenZone(_ point: CGPoint) -> Bool {
        Self.zone(openFrame, contains: point)
    }
}
