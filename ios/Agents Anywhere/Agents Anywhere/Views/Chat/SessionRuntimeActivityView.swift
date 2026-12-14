import Foundation
import SwiftUI

/// Live runtime activity belongs above the composer, not in the scrollable
/// timeline where it reads like another conversation record.
struct SessionRuntimeActivityView: View {
    let chat: SessionChatModel

    var body: some View {
        if let startedAt = chat.activeTaskStartedAt {
            RuntimeElapsedActivity(runtime: chat.agentName, startedAt: startedAt)
        } else if let text = chat.sendingPlaceholder {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
            .frame(maxWidth: ChatControlMetrics.maximumContentWidth)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chat.runtime.activity")
        }
    }
}

private struct RuntimeElapsedActivity: View {
    let runtime: String
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text(String(localized: "\(runtime) 正在处理任务…"))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("·")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text(elapsedClock(context.date.timeIntervalSince(startedAt)))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
            .frame(maxWidth: ChatControlMetrics.maximumContentWidth)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chat.runtime.activity")
        }
    }

    private func elapsedClock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}
