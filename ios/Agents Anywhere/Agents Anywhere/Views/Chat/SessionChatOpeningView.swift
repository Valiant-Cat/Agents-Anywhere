import SwiftUI

/// Lightweight first-open state. Cached sessions skip this as soon as their
/// first page is projected; cold opens keep the same page structure while the
/// snapshot arrives.
struct SessionChatOpeningView: View {
    let error: String?
    let controls: ChatControlMetrics
    let onRetry: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let error {
                errorState(error)
            } else {
                loadingSkeleton
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private var loadingSkeleton: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 24) {
                    assistantBlock([0.78, 0.94, 0.56])
                    userBubble(width: 204, height: 46)
                    assistantBlock([0.88, 0.62])
                    userBubble(width: 148, height: 42)
                    assistantBlock([0.92, 0.72, 0.48])
                }
                .modifier(ChatPageContentColumn(horizontalInset: nil))
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "正在加载会话"))
            composerSkeleton
        }
        .modifier(OpeningSkeletonPulse())
    }

    private var composerSkeleton: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 0) {
                Circle()
                    .fill(placeholderFill)
                    .frame(width: controls.sendDiameter, height: controls.sendDiameter)
                    .frame(width: controls.touchTarget, height: controls.touchTarget)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(placeholderFill.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .frame(height: 14)
                    .padding(.leading, controls.collapsedTextGap)
                    .padding(.trailing, 8)

                Circle()
                    .fill(placeholderFill.opacity(0.9))
                    .frame(width: controls.sendDiameter, height: controls.sendDiameter)
                    .frame(width: controls.touchTarget, height: controls.touchTarget)
            }
            .padding(.horizontal, controls.collapsedInset)
            .frame(height: controls.diameter)
            .glassEffect(.regular, in: .rect(cornerRadius: controls.collapsedCornerRadius))
        }
        .padding(.horizontal, ChatControlMetrics.composerHorizontalInset)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: ChatControlMetrics.maximumContentWidth)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func assistantBlock(_ widths: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(placeholderFill)
                        .frame(width: geometry.size.width * width, height: 12)
                }
                .frame(height: 12)
            }
        }
    }

    private func userBubble(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(placeholderFill.opacity(0.78))
                .frame(width: width, height: height)
        }
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 14) {
            AppSymbol("exclamationmark.triangle", size: 26)
                .foregroundStyle(.secondary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(String(localized: "重试"), action: onRetry)
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var placeholderFill: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.075)
    }
}

private struct OpeningSkeletonPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 0.78 : dimmed ? 0.48 : 0.88)
            .onAppear { startPulseIfNeeded() }
            .onChange(of: reduceMotion) { _, _ in startPulseIfNeeded() }
    }

    private func startPulseIfNeeded() {
        guard !reduceMotion else {
            dimmed = false
            return
        }
        dimmed = false
        withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
            dimmed = true
        }
    }
}
