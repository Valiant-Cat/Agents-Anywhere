import Foundation
import Testing
@testable import ClientCore

@Suite struct TimelineHistoryPrefetchTests {
    private func viewport(distanceFromTop: CGFloat, visibleHeight: CGFloat = 800) -> TimelineViewport {
        TimelineViewport(contentHeight: 4000, containerHeight: visibleHeight + 200,
            topInset: 80, bottomInset: 120, offsetY: distanceFromTop - 80)
    }

    @Test func viewportDistanceIncludesTopInsetAndClampsOverscroll() {
        #expect(viewport(distanceFromTop: 0).distanceFromTop == 0)
        #expect(viewport(distanceFromTop: 520).distanceFromTop == 520)
        let overscrolled = TimelineViewport(contentHeight: 4000, containerHeight: 1000,
            topInset: 80, bottomInset: 120, offsetY: -180)
        #expect(overscrolled.distanceFromTop == 0)
    }

    @Test func prefetchDistanceStaysBetweenAUsefulPortionAndACap() {
        #expect(TimelineHistoryPrefetch.distance(for: viewport(distanceFromTop: 0, visibleHeight: 300)) == 360)
        #expect(TimelineHistoryPrefetch.distance(for: viewport(distanceFromTop: 0, visibleHeight: 800)) == 600)
        #expect(TimelineHistoryPrefetch.distance(for: viewport(distanceFromTop: 0, visibleHeight: 1400)) == 720)
    }

    @Test func oneApproachLoadsOnlyOnePageUntilTheReaderMovesAwayOrRetries() {
        var prefetch = TimelineHistoryPrefetch()
        let nearTop = viewport(distanceFromTop: 120)
        // Unavailable requests cannot consume the approach.
        let unavailable = prefetch.shouldBegin(in: nearTop, canLoad: false)
        let firstApproach = prefetch.shouldBegin(in: nearTop, canLoad: true)
        let repeatedNearTop = prefetch.shouldBegin(in: nearTop, canLoad: true)
        #expect(!unavailable && firstApproach && !repeatedNearTop)

        // Scrolling back down re-arms the next deliberate approach.
        let awayFromTop = viewport(distanceFromTop: 800)
        let movedAway = prefetch.shouldBegin(in: awayFromTop, canLoad: true)
        let secondApproach = prefetch.shouldBegin(in: nearTop, canLoad: true)
        #expect(!movedAway && secondApproach)
    }

    @Test func failedOrManualRequestsDoNotRetryWhileStillNearTheTop() {
        for manual in [false, true] {
            var prefetch = TimelineHistoryPrefetch()
            let nearTop = viewport(distanceFromTop: 120)
            if manual {
                prefetch.requestStarted()
            } else {
                let startsAutomatically = prefetch.shouldBegin(in: nearTop, canLoad: true)
                #expect(startsAutomatically)
            }
            // A request that failed or added too little remains disarmed.
            let retriesAtTop = prefetch.shouldBegin(in: nearTop, canLoad: true)
            #expect(!retriesAtTop)
            // Moving only within the hysteresis margin does not arm a retry loop.
            let retriesInsideMargin = prefetch.shouldBegin(
                in: viewport(distanceFromTop: 680), canLoad: true)
            #expect(!retriesInsideMargin)
            // Deliberately moving away and approaching again allows one retry.
            let rearmed = prefetch.shouldBegin(
                in: viewport(distanceFromTop: 800), canLoad: true)
            let retriesAfterReturn = prefetch.shouldBegin(in: nearTop, canLoad: true)
            #expect(!rearmed && retriesAfterReturn)
        }
    }
}
