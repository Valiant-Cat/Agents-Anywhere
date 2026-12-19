import Foundation
import Testing
@testable import ClientCore

@Suite struct TimelineNavigationTests {
    private func viewport(offset: CGFloat = 0, height: CGFloat = 2000, container: CGFloat = 800) -> TimelineViewport {
        TimelineViewport(contentHeight: height, containerHeight: container, topInset: 80, bottomInset: 120, offsetY: offset)
    }
    private func nextCommand(_ state: inout TimelineScrollState) throws -> TimelineScrollState.BottomCommand {
        let request = try #require(state.pendingBottomRequest)
        let command = state.begin(request)
        return try #require(command)
    }
    private func visibility(_ state: inout TimelineScrollState, end: Bool) {
        state.tailVisibilityChanged(end)
    }

    private func openedAtBottom() throws -> TimelineScrollState {
        var state = TimelineScrollState()
        state.geometryChanged(viewport(offset: 1320))
        visibility(&state, end: true)
        state.open()
        #expect(state.mode == .following && state.pendingBottomRequest == nil)
        return state
    }

    @Test func actualTailVisibilityWinsOverContentSizeAndInsetEstimates() throws {
        // The UI supplies real marker visibility. Deliberately vary geometry
        // without manufacturing an expected native "bottom offset" in the test.
        for geometry in [viewport(offset: 500), viewport(offset: 900, container: 500),
            viewport(offset: -80, height: 200), viewport(offset: -80, height: 32)] {
            var state = try openedAtBottom()
            state.browseHistory()
            state.geometryChanged(geometry)
            visibility(&state, end: true)
            #expect(!state.showsBottomButton())
            visibility(&state, end: false)
            #expect(state.showsBottomButton())
        }
    }

    @Test func endMarkerIsMeasuredByItsFirstVisibilityCallback() {
        var tail = TimelineTailVisibility()
        #expect(!tail.isMeasured)
        tail.update(visible: false)
        #expect(tail.isMeasured && !tail.isAtBottom)
        tail.update(visible: true)
        #expect(tail.isMeasured && tail.isAtBottom)
    }

    @Test func openingStartsAtBottomWithoutAnimatingThroughTheTimeline() throws {
        var state = TimelineScrollState()
        state.geometryChanged(viewport(offset: 1320))
        visibility(&state, end: true)
        state.open()
        #expect(state.mode == .following)
        #expect(state.pendingBottomRequest == nil && !state.showsBottomButton())

        let generation = state.navigationGeneration
        state.open()
        #expect(state.navigationGeneration == generation && state.pendingBottomRequest == nil)

        // If native layout settles away from the tail after opening, the
        // existing following logic still corrects it.
        state.geometryChanged(viewport(offset: 1100, height: 2200))
        visibility(&state, end: false)
        #expect(state.pendingBottomRequest != nil && state.showsBottomButton())
    }

    @Test func followingKeepsNativeBottomEdgeUntilTheReaderTakesOver() throws {
        var state = TimelineScrollState()
        #expect(!state.keepsBottomPosition)
        state.geometryChanged(viewport(offset: 1320))
        visibility(&state, end: true)
        state.open()
        #expect(state.keepsBottomPosition)

        state.phaseChanged(.tracking, viewport: viewport(offset: 1320))
        #expect(!state.keepsBottomPosition)
        state.phaseChanged(.interacting, viewport: viewport(offset: 1100))
        visibility(&state, end: false)
        state.phaseChanged(.idle, viewport: viewport(offset: 1100))
        state.settleUserScroll()
        #expect(!state.keepsBottomPosition)

        visibility(&state, end: true)
        state.phaseChanged(.tracking, viewport: viewport(offset: 1320))
        state.phaseChanged(.idle, viewport: viewport(offset: 1320))
        state.settleUserScroll()
        #expect(state.keepsBottomPosition)

        state.setNavigationSuspended(true)
        #expect(!state.keepsBottomPosition)
        state.setNavigationSuspended(false)
        #expect(state.keepsBottomPosition)

        state.browseHistory()
        #expect(!state.keepsBottomPosition)
        state.requestBottom()
        #expect(!state.keepsBottomPosition)
        let command = try nextCommand(&state)
        let completed = state.complete(command)
        #expect(completed)
        #expect(state.keepsBottomPosition)

        state.setInteractionPresented(true)
        #expect(!state.keepsBottomPosition)
    }

    @Test func viewportResizeDoesNotIssueSecondBottomAnimation() throws {
        var state = try openedAtBottom()

        // Keyboard and composer layout changes alter the viewport height. The
        // native bottom anchor owns that movement even if the tail probe
        // reports a transient invisible sample.
        state.geometryChanged(viewport(offset: 1320, height: 2000, container: 410))
        visibility(&state, end: false)
        #expect(state.keepsBottomPosition)
        #expect(state.pendingBottomRequest == nil)

        // Actual content growth still follows the newest row.
        state.geometryChanged(viewport(offset: 1320, height: 2160, container: 410))
        #expect(state.pendingBottomRequest != nil)
    }

    @Test func contentFollowedByNativeAnchorDoesNotPoisonALaterViewportResize() throws {
        var state = try openedAtBottom()

        // This growth is already followed by the native bottom anchor and
        // never reports the tail as offscreen.
        state.geometryChanged(viewport(offset: 1320, height: 2160))
        #expect(state.pendingBottomRequest == nil)

        // A later keyboard/composer resize must not treat the old growth as a
        // fresh reason to animate back to the bottom.
        state.geometryChanged(viewport(offset: 1320, height: 2160, container: 410))
        visibility(&state, end: false)
        #expect(state.keepsBottomPosition)
        #expect(state.pendingBottomRequest == nil)
    }

    @Test func offsetCallbacksCannotRestartAnAnimationForUnchangedLayout() throws {
        var state = try openedAtBottom()
        state.geometryChanged(viewport(offset: 1320, height: 2200))
        visibility(&state, end: false)
        let command = try nextCommand(&state)
        state.phaseChanged(.animating, viewport: viewport(offset: 1320, height: 2200))
        for offset in stride(from: 1325.0, through: 1515.0, by: 5) {
            state.geometryChanged(viewport(offset: offset, height: 2200))
            #expect(state.pendingBottomRequest == nil && state.showsBottomButton())
        }
        state.phaseChanged(.idle, viewport: viewport(offset: 1520, height: 2200))
        visibility(&state, end: true)
        let completed = state.complete(command)
        #expect(completed)
        #expect(state.pendingBottomRequest == nil && !state.showsBottomButton())
    }

    @Test func newerStreamingLayoutSupersedesOnlyTheOldAnimation() throws {
        var state = try openedAtBottom()
        state.geometryChanged(viewport(offset: 1320, height: 2200))
        visibility(&state, end: false)
        let first = try nextCommand(&state)
        state.geometryChanged(viewport(offset: 1400, height: 2400))
        let second = try nextCommand(&state)
        let completedFirst = state.complete(first)
        #expect(!completedFirst && state.activeCommand == second)
        state.geometryChanged(viewport(offset: 1720, height: 2400))
        visibility(&state, end: true)
        let completedSecond = state.complete(second)
        #expect(completedSecond && state.pendingBottomRequest == nil)
    }

    @Test func bottomButtonStaysVisibleUntilTheTailActuallyReachesTheBottom() throws {
        var state = try openedAtBottom()
        visibility(&state, end: false)
        for phase in [TimelineScrollState.Phase.tracking, .interacting, .decelerating, .animating, .idle] {
            state.phaseChanged(phase, viewport: viewport(offset: 900))
            #expect(state.showsBottomButton())
        }

        state.requestBottom()
        let command = try nextCommand(&state)
        #expect(state.showsBottomButton())
        let completed = state.complete(command)
        #expect(completed)
        #expect(state.showsBottomButton())

        visibility(&state, end: true)
        #expect(!state.showsBottomButton())
    }

    @Test func manualReadingSurvivesLateLayoutAndCannotSnapBackOnIdle() throws {
        var state = try openedAtBottom()
        state.phaseChanged(.tracking, viewport: viewport(offset: 1320))
        state.phaseChanged(.interacting, viewport: viewport(offset: 900))
        state.geometryChanged(viewport(offset: 1320)) // Older cached measurement.
        state.phaseChanged(.idle, viewport: viewport(offset: 900))
        // A phase callback alone must not use the old visible end marker.
        #expect(state.mode == .reading && state.needsUserScrollSettlement)
        visibility(&state, end: false)
        state.settleUserScroll()
        #expect(state.mode == .reading && state.showsBottomButton())
        state.geometryChanged(viewport(offset: 900, height: 2300))
        #expect(state.pendingBottomRequest == nil && state.showsBottomButton())
        for phase in [TimelineScrollState.Phase.tracking, .interacting, .decelerating, .animating] {
            state.phaseChanged(phase, viewport: viewport(offset: 900))
            #expect(state.showsBottomButton())
        }
    }

    @Test func onlyTheTrueEndMarkerResumesFollowingAfterAManualScroll() throws {
        for (arrived, expected) in [(true, TimelineScrollState.Mode.following), (false, .reading)] {
            var state = try openedAtBottom()
            visibility(&state, end: false)
            state.phaseChanged(.interacting, viewport: viewport(offset: 1000))
            state.phaseChanged(.idle, viewport: viewport(offset: 1100))
            // Arrival can be reported after idle. Only the true end marker may
            // restore following after settlement.
            visibility(&state, end: arrived)
            state.settleUserScroll()
            #expect(state.mode == expected && state.showsBottomButton() == (expected == .reading))
            state.geometryChanged(viewport(offset: 1100, height: 2200))
            visibility(&state, end: false)
            #expect((state.pendingBottomRequest != nil) == (expected == .following))
        }
    }

    @Test func explicitReturnSurvivesOldDecelerationButANewDragCancelsIt() throws {
        var state = try openedAtBottom()
        state.phaseChanged(.tracking, viewport: viewport(offset: 1000))
        state.phaseChanged(.decelerating, viewport: viewport(offset: 900))
        visibility(&state, end: false)
        state.requestBottom()
        let command = try nextCommand(&state)
        state.phaseChanged(.idle, viewport: viewport(offset: 850))
        #expect(state.returningToBottom && state.activeCommand == command && state.showsBottomButton())
        state.phaseChanged(.animating, viewport: viewport(offset: 1000))
        #expect(state.showsBottomButton())
        let began = state.phaseChanged(.interacting, viewport: viewport(offset: 1000))
        let completed = state.complete(command)
        #expect(began && !completed && state.pendingBottomRequest == nil && state.showsBottomButton())
        state.phaseChanged(.idle, viewport: viewport(offset: 800))
        #expect(state.mode == .reading && state.showsBottomButton())
    }

    @Test func bottomPillCanReappearAfterEveryCompletedReturn() throws {
        var state = try openedAtBottom()
        for offset in [900.0, 700.0, 1000.0] {
            state.phaseChanged(.tracking, viewport: viewport(offset: 1320))
            state.phaseChanged(.interacting, viewport: viewport(offset: offset))
            visibility(&state, end: false)
            #expect(state.showsBottomButton())
            state.phaseChanged(.idle, viewport: viewport(offset: offset))
            state.settleUserScroll()
            #expect(state.showsBottomButton() && state.pendingBottomRequest == nil)
            state.requestBottom()
            let command = try nextCommand(&state)
            #expect(state.showsBottomButton())
            state.phaseChanged(.animating, viewport: viewport(offset: offset))
            visibility(&state, end: true)
            state.phaseChanged(.idle, viewport: viewport(offset: 1320))
            let completed = state.complete(command)
            #expect(completed && !state.showsBottomButton() && state.pendingBottomRequest == nil)
        }
    }

    @Test func approvalsCancelQueuedFollowingAndReturnAfterTheFooterShrinks() throws {
        var state = try openedAtBottom()
        state.geometryChanged(viewport(offset: 1320, height: 2200))
        visibility(&state, end: false)
        let queued = try #require(state.pendingBottomRequest)
        state.setInteractionPresented(true)
        let obsolete = state.begin(queued)
        #expect(obsolete == nil)
        let card = TimelineViewport(contentHeight: 2200, containerHeight: 800, topInset: 80, bottomInset: 360, offsetY: 1320)
        state.geometryChanged(card)
        #expect(state.mode == .reading && state.pendingBottomRequest == nil && state.showsBottomButton())
        state.requestBottom() // An accepted response with other cards still present.
        let command = try nextCommand(&state)
        state.geometryChanged(.init(contentHeight: 2200, containerHeight: 800, topInset: 80, bottomInset: 360, offsetY: 1760))
        visibility(&state, end: true)
        let completed = state.complete(command)
        #expect(completed && state.mode == .reading)
        state.geometryChanged(.init(contentHeight: 2250, containerHeight: 800, topInset: 80, bottomInset: 360, offsetY: 1760))
        #expect(state.pendingBottomRequest == nil)
        state.setInteractionPresented(false)
        state.geometryChanged(viewport(offset: 1520, height: 2250))
        let resized = try #require(state.pendingBottomRequest)
        #expect(resized.contentHeight == 2250 && state.returningToBottom)
    }

    @Test func anExistingApprovalDoesNotCreateAnOpeningAnimation() throws {
        var state = TimelineScrollState()
        state.geometryChanged(viewport(offset: 1320))
        visibility(&state, end: true)
        state.open(interactionPresented: true)
        state.setInteractionPresented(true)
        #expect(state.mode == .reading && state.pendingBottomRequest == nil && !state.showsBottomButton())
    }

    @Test func drawerMotionAndOcclusionSuspendFollowingWithoutLosingReadingIntent() throws {
        for reading in [false, true] {
            var state = try openedAtBottom()
            if reading { state.browseHistory() }
            let generation = state.navigationGeneration
            state.setNavigationSuspended(true)
            state.geometryChanged(viewport(offset: 1320, height: 2250))
            visibility(&state, end: false)
            state.phaseChanged(.interacting, viewport: viewport(offset: 1320, height: 2250))
            #expect(state.navigationGeneration == generation)
            #expect(state.pendingBottomRequest == nil && !state.showsBottomButton())
            state.setNavigationSuspended(false)
            state.phaseChanged(.idle, viewport: viewport(offset: 1320, height: 2250))
            #expect((state.pendingBottomRequest == nil) == reading)
            #expect(state.showsBottomButton())
        }
    }

    @Test func closingDrawerCannotLetAnOldCompletionReleaseTheNewAnimation() throws {
        var state = TimelineScrollState()
        state.geometryChanged(viewport())
        visibility(&state, end: false)
        state.open()
        let first = try nextCommand(&state)
        state.setNavigationSuspended(true)
        state.setNavigationSuspended(false)
        let second = try nextCommand(&state)
        let completedFirst = state.complete(first)
        #expect(first.id != second.id && !completedFirst && state.activeCommand == second)
    }

    @Test func stationaryBottomAndSubpixelLayoutDoNotProduceCorrectionLoops() throws {
        var state = try openedAtBottom()
        for delta in [0.25, -0.25, 0, 1, -1, 0] {
            state.geometryChanged(viewport(offset: 1320, height: 2000 + delta))
            #expect(state.pendingBottomRequest == nil && !state.showsBottomButton())
        }
        state.setNavigationSuspended(true)
        state.setNavigationSuspended(false)
        #expect(state.pendingBottomRequest == nil && !state.showsBottomButton())
    }

    @Test func anUnchangedFailedNativeTargetIsNotRetriedInALayoutLoop() throws {
        var state = TimelineScrollState()
        state.geometryChanged(viewport())
        visibility(&state, end: false)
        state.open()
        let command = try nextCommand(&state)
        let completed = state.complete(command)
        #expect(completed)
        for offset in [0.0, 0.25, 0, 0.5] {
            state.geometryChanged(viewport(offset: offset))
            #expect(state.pendingBottomRequest == nil && state.showsBottomButton())
        }
        state.requestBottom()
        #expect(state.pendingBottomRequest != nil)
    }

    @Test func aNewGestureInvalidatesHistoryRestorationAndPendingReturns() throws {
        var state = try openedAtBottom()
        state.browseHistory()
        let request = state.navigationGeneration
        state.phaseChanged(.interacting, viewport: viewport(offset: 800))
        #expect(state.navigationGeneration != request)
        let gesture = state.navigationGeneration
        state.phaseChanged(.interacting, viewport: viewport(offset: 700))
        #expect(state.navigationGeneration == gesture)
        state.requestBottom()
        state.phaseChanged(.idle, viewport: viewport(offset: 700))
        #expect(state.returningToBottom && state.pendingBottomRequest != nil)
    }

    @Test func eachHistoryEdgeNeedsOneFreshPullOnAnAlreadyVisiblePrompt() {
        for edge in [TimelineHistoryPull.Edge.older, .latest] {
            var pull = TimelineHistoryPull(edge: edge)
            let direction: CGFloat = edge == .older ? -1 : 1
            pull.begin(at: viewport(), promptVisible: true, canLoad: true)
            pull.update(viewport(offset: direction * 30))
            #expect(pull.isReady)
            let first = pull.end(), second = pull.end()
            #expect(first && !second)
            pull.update(viewport(offset: direction * 60))
            let inertia = pull.end()
            #expect(!inertia)
            pull.begin(at: viewport(), promptVisible: false, canLoad: true)
            pull.update(viewport(offset: direction * 30))
            let firstArrival = pull.end()
            #expect(!firstArrival)
            // A failed page read can be retried by a new deliberate pull.
            pull.begin(at: viewport(), promptVisible: true, canLoad: true)
            pull.update(viewport(offset: direction * 30))
            let retry = pull.end()
            #expect(retry)
        }
    }

    @Test func historyPullCancelsOnResizingReversalOrExistingRequests() {
        for edge in [TimelineHistoryPull.Edge.older, .latest] {
            var pull = TimelineHistoryPull(edge: edge)
            let direction: CGFloat = edge == .older ? -1 : 1
            pull.begin(at: viewport(), promptVisible: true, canLoad: false)
            pull.update(viewport(offset: direction * 50))
            #expect(!pull.isReady)
            pull.begin(at: viewport(), promptVisible: true, canLoad: true)
            pull.update(viewport(offset: direction * 50, height: 2020))
            #expect(!pull.isReady)
            pull.begin(at: viewport(), promptVisible: true, canLoad: true)
            pull.update(viewport(offset: direction * 50, container: 500))
            #expect(!pull.isReady)
            pull.begin(at: viewport(), promptVisible: true, canLoad: true)
            pull.update(viewport(offset: direction * 40))
            pull.update(viewport(offset: direction * 5))
            let reversed = pull.end()
            #expect(!reversed)
        }
    }
}
