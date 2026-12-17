import Foundation

/// Starts one older-page request while the reader is still approaching the
/// top. The arm is consumed before the request so a failed or very short page
/// cannot retry in a geometry feedback loop.
nonisolated struct TimelineHistoryPrefetch: Equatable {
    private static let viewportFraction: CGFloat = 0.75
    private static let minimumDistance: CGFloat = 360
    private static let maximumDistance: CGFloat = 720
    private static let rearmMargin: CGFloat = 96
    private var isArmed = true

    static func distance(for viewport: TimelineViewport) -> CGFloat {
        min(max(viewport.visibleHeight * viewportFraction, minimumDistance), maximumDistance)
    }

    mutating func shouldBegin(in viewport: TimelineViewport, canLoad: Bool) -> Bool {
        guard viewport.isMeasured else { return false }
        let distance = Self.distance(for: viewport)
        if viewport.distanceFromTop > distance + Self.rearmMargin {
            isArmed = true
        }
        guard canLoad, isArmed, viewport.distanceFromTop <= distance else { return false }
        isArmed = false
        return true
    }

    mutating func requestStarted() {
        isArmed = false
    }
}
