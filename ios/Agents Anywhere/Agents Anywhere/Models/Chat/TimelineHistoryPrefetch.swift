import Foundation

/// Starts one older-page request at the same 96-point threshold as Desktop.
/// The arm is consumed before the request, then restored only after a page
/// made progress. A failed or empty page therefore cannot retry in a geometry
/// feedback loop, while a short first page can keep filling the viewport one
/// page at a time.
nonisolated struct TimelineHistoryPrefetch: Equatable {
    static let triggerDistance: CGFloat = 96
    private static let rearmMargin: CGFloat = 96
    private var isArmed = true

    static func needsOlderPage(in viewport: TimelineViewport) -> Bool {
        viewport.isMeasured && viewport.contentHeight <= viewport.visibleHeight
    }

    mutating func shouldBegin(in viewport: TimelineViewport, canLoad: Bool) -> Bool {
        guard viewport.isMeasured else { return false }
        if viewport.distanceFromTop > Self.triggerDistance + Self.rearmMargin {
            isArmed = true
        }
        let withinTrigger = viewport.distanceFromTop <= Self.triggerDistance
            || Self.needsOlderPage(in: viewport)
        guard canLoad, isArmed, withinTrigger else { return false }
        isArmed = false
        return true
    }

    mutating func pageLoaded(madeProgress: Bool) {
        guard madeProgress else { return }
        isArmed = true
    }

    mutating func requestStarted() {
        isArmed = false
    }
}
