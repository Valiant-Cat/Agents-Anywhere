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

    @Test func prefetchMatchesDesktopAndTriggersOnlyNearTheTop() {
        var prefetch = TimelineHistoryPrefetch()
        let outsideTrigger = prefetch.shouldBegin(
            in: viewport(distanceFromTop: 97), canLoad: true)
        #expect(!outsideTrigger)
        let insideTrigger = prefetch.shouldBegin(
            in: viewport(distanceFromTop: 96), canLoad: true)
        #expect(insideTrigger)
    }

    @Test func shortFirstPageKeepsAskingForPagesAfterProgress() {
        let short = TimelineViewport(contentHeight: 420, containerHeight: 800,
            topInset: 0, bottomInset: 0, offsetY: 0)
        #expect(TimelineHistoryPrefetch.needsOlderPage(in: short))
        let scrollable = TimelineViewport(contentHeight: 900, containerHeight: 800,
            topInset: 0, bottomInset: 0, offsetY: 0)
        #expect(!TimelineHistoryPrefetch.needsOlderPage(in: scrollable))
        #expect(!TimelineHistoryPrefetch.needsOlderPage(in: TimelineViewport()))

        var prefetch = TimelineHistoryPrefetch()
        let firstRequest = prefetch.shouldBegin(in: short, canLoad: true)
        #expect(firstRequest)
        // The request consumes the arm. Success re-arms only after real progress.
        let repeatedRequest = prefetch.shouldBegin(in: short, canLoad: true)
        #expect(!repeatedRequest)
        prefetch.pageLoaded(madeProgress: false)
        let requestWithoutProgress = prefetch.shouldBegin(in: short, canLoad: true)
        #expect(!requestWithoutProgress)
        prefetch.pageLoaded(madeProgress: true)
        let requestAfterProgress = prefetch.shouldBegin(in: short, canLoad: true)
        #expect(requestAfterProgress)
    }

    @Test func oneApproachLoadsOnlyOnePageUntilTheReaderMovesAwayOrRetries() {
        var prefetch = TimelineHistoryPrefetch()
        let nearTop = viewport(distanceFromTop: 80)
        // Unavailable requests cannot consume the approach.
        let unavailable = prefetch.shouldBegin(in: nearTop, canLoad: false)
        let firstApproach = prefetch.shouldBegin(in: nearTop, canLoad: true)
        let repeatedNearTop = prefetch.shouldBegin(in: nearTop, canLoad: true)
        #expect(!unavailable && firstApproach && !repeatedNearTop)

        // Scrolling back down re-arms the next deliberate approach.
        let awayFromTop = viewport(distanceFromTop: 800)
        let movedAway = prefetch.shouldBegin(in: awayFromTop, canLoad: true)
        let secondApproach = prefetch.shouldBegin(in: nearTop, canLoad: true)
        let repeatedSecondApproach = prefetch.shouldBegin(
            in: viewport(distanceFromTop: 96), canLoad: true)
        #expect(!movedAway && secondApproach && !repeatedSecondApproach)
    }

    @Test func failedOrManualRequestsDoNotRetryWhileStillNearTheTop() {
        for manual in [false, true] {
            var prefetch = TimelineHistoryPrefetch()
            let nearTop = viewport(distanceFromTop: 80)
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
                in: viewport(distanceFromTop: 150), canLoad: true)
            #expect(!retriesInsideMargin)
            // Deliberately moving away and approaching again allows one retry.
            let rearmed = prefetch.shouldBegin(
                in: viewport(distanceFromTop: 800), canLoad: true)
            let retriesAfterReturn = prefetch.shouldBegin(
                in: viewport(distanceFromTop: 96), canLoad: true)
            #expect(!rearmed && retriesAfterReturn)
        }
    }
}
