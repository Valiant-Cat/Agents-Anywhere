import SwiftUI

/// Assistant-side waiting feedback. Message delivery remains on the user
/// bubble while runtime work appears where the next reply will begin.
struct AssistantTypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = true
    @State private var isRevealed = false
    @ScaledMetric(relativeTo: .body) private var dotSize: CGFloat = 7
    @ScaledMetric(relativeTo: .body) private var bounceHeight: CGFloat = 4

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 30,
                paused: reduceMotion || !isVisible || !isRevealed || scenePhase != .active
            )
        ) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: dotSize * 0.8) {
                ForEach(0..<3, id: \.self) { index in
                    let lift = reduceMotion ? 0 : bounce(time, index: index)
                    Circle()
                        .fill(.secondary)
                        .frame(width: dotSize, height: dotSize)
                        .opacity(reduceMotion ? 0.65 : 0.45 + 0.45 * Double(lift))
                        .offset(y: -bounceHeight * lift)
                }
            }
            .frame(minHeight: 28, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(isRevealed ? 1 : 0)
        .task {
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard !Task.isCancelled else { return }
            if reduceMotion { isRevealed = true }
            else { withAnimation(.easeOut(duration: 0.16)) { isRevealed = true } }
        }
        .onScrollVisibilityChange { isVisible = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "正在等待回复"))
        .accessibilityIdentifier("chat.assistant.typing")
    }

    private func bounce(_ time: TimeInterval, index: Int) -> CGFloat {
        let cycle = 1.25
        let phase = ((time - Double(index) * 0.14)
            .truncatingRemainder(dividingBy: cycle)) / cycle
        guard phase >= 0, phase <= 0.42 else { return 0 }
        return CGFloat(sin(phase / 0.42 * .pi))
    }
}

/// The elapsed clock belongs to an already-visible assistant response, not to
/// the three-dot waiting animation that precedes the first response content.
struct AssistantTaskElapsedIndicator: View {
    let startedAt: Date
    let agentName: String

    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.small)
                .tint(.secondary)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text("\(agentName) \(String(localized: "正在处理任务"))")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            TimelineElapsedLabel(
                activity: TimelineActivity(startedAt: startedAt, endedAt: nil, isActive: true),
                leadingSeparator: true
            )
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat.assistant.elapsed")
    }
}

struct TimelineElapsedLabel: View {
    let activity: TimelineActivity
    var leadingSeparator = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = true

    @ViewBuilder var body: some View {
        if activity.isActive {
            TimelineView(
                .animation(
                    minimumInterval: 1,
                    paused: !isVisible || scenePhase != .active
                )
            ) { context in
                label(interval: context.date.timeIntervalSince(activity.startedAt))
            }
            .onScrollVisibilityChange { isVisible = $0 }
        } else if let duration = activity.staticDuration {
            label(interval: duration)
        }
    }

    private func label(interval: TimeInterval) -> some View {
        let clock = TimelineElapsedClock.string(interval)
        return HStack(spacing: 4) {
            if leadingSeparator {
                Text("·").font(.footnote.weight(.medium)).foregroundStyle(.tertiary)
            }
            Text("\(String(localized: "用时")) \(clock)")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "执行用时"))
        .accessibilityValue(clock)
    }
}

enum TimelineElapsedClock {
    static func string(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}
