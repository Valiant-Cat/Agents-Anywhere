import SwiftUI

struct ChatComposer: View {
    @Bindable var draft: ComposerDraft
    let editor: ComposerEditorController
    let isStreaming: Bool
    var canSend = true
    var canStop = true
    var isBusy = false
    var optionsPresented = false
    var optionsBusy = false
    var placeholder = String(localized: "询问 Agents")
    let maximumEditorHeight: CGFloat
    let controls: ChatControlMetrics
    let onSend: () -> Void
    let onStop: () -> Void
    let onOptions: () -> Void
    var takeoverEnabled: Bool?
    var canChangeTakeover = false
    var onTakeoverChange: (Bool) -> Void = { _ in }
    var goalDraftActive = false
    var onCancelGoalDraft: () -> Void = {}
    /// Reports draft mutations from this subtree only. Persisting the draft
    /// must not make the page root observe the editor's text.
    var onDraftChange: () -> Void = {}
    /// Reports only the collapsed/expanded layout state to avoid making the
    /// page root observe every keystroke through `draft.text`.
    var onExpansionChange: (Bool) -> Void = { _ in }
    /// While the Agent runs and messages can queue, a typed draft is sent to
    /// the queue; an empty draft still stops the turn.
    var queueMode = false
    /// Other ways to send, offered on long-press of the send button.
    var alternativeDeliveries: [V2MessageDelivery] = []
    var onSendWith: (V2MessageDelivery) -> Void = { _ in }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            composerSurface
        }
        .padding(.horizontal, ChatControlMetrics.composerHorizontalInset)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: draft.isExpanded)
        // The composer is the only subtree that already re-evaluates on every
        // keystroke, including each Chinese IME marked-text update. Observing
        // the draft from the page root re-evaluated the whole conversation.
        .onChange(of: draft.text) { _, _ in onDraftChange() }
        .onChange(of: draft.attachments) { _, _ in onDraftChange() }
        .onChange(of: draft.isExpanded, initial: true) { _, expanded in
            onExpansionChange(expanded)
        }
    }

    private var composerSurface: some View {
        VStack(spacing: 0) {
            if goalDraftActive { goalDraftTag }
            if !draft.attachments.isEmpty { attachmentTray }
            composerLayout
        }
        .glassEffect(.regular.interactive(), in: .rect(
            cornerRadius: draft.isExpanded ? controls.expandedCornerRadius : controls.collapsedCornerRadius
        ))
        .glassEffectID("composer", in: glass)
    }

    private var composerLayout: some View {
        ComposerLayout(
            expanded: draft.isExpanded,
            maximumEditorHeight: maximumEditorHeight,
            controls: controls
        ) {
            leadingControls
            editorArea
            trailingControls
        }
    }

    private var leadingControls: some View {
        HStack(spacing: 8) {
            Button(action: onOptions) {
                AppSymbol(optionsPresented ? "xmark" : "plus", size: controls.controlIconSize)
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(AppTheme.primaryText(colorScheme))
                    .frame(width: controls.sendDiameter, height: controls.sendDiameter)
                    .background(
                        Circle().fill(optionsPresented
                            ? AppTheme.sidebarSelectionFill(colorScheme)
                            : AppTheme.groupedFill(colorScheme))
                    )
                    .overlay {
                        Circle().strokeBorder(
                            AppTheme.secondaryControlStroke(colorScheme),
                            lineWidth: 0.8
                        )
                    }
                    .frame(width: controls.touchTarget, height: controls.touchTarget)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(optionsBusy)
            .opacity(optionsBusy ? 0.45 : 1)
            .accessibilityLabel(optionsPresented
                ? String(localized: "关闭")
                : String(localized: "附件与对话选项"))
            .accessibilityIdentifier("chat.composer.options")
        }
    }

    private var editorArea: some View {
        ZStack(alignment: .topLeading) {
            if draft.text.isEmpty {
                Text(placeholder)
                    .font(.body)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .allowsHitTesting(false)
            }
            NativeComposerEditor(
                draft: draft,
                controller: editor,
                maximumHeight: maximumEditorHeight,
                onCommandSend: onSend
            )
        }
    }

    private var trailingControls: some View {
        HStack(spacing: 8) {
            if draft.isExpanded, let takeoverEnabled {
                takeoverControl(enabled: takeoverEnabled)

                Rectangle()
                    .fill(Color.secondary.opacity(0.24))
                    .frame(width: 1, height: 24)
                    .accessibilityHidden(true)
            }
            sendButton
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func takeoverControl(enabled: Bool) -> some View {
        HStack(spacing: 5) {
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { next in
                    editor.finishEditing()
                    draft.isFocused = false
                    onTakeoverChange(next)
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            // Keep the white thumb distinct from the track in dark mode.
            .tint(.green)
            .accessibilityLabel(String(localized: "接管会话"))
            .accessibilityIdentifier("chat.composer.takeover")
            Text(String(localized: "接管"))
                .font(.footnote.weight(.medium))
                .lineLimit(1)
                .accessibilityHidden(true)
        }
        .disabled(!canChangeTakeover)
        .frame(minHeight: controls.touchTarget)
    }

    private var sendButton: some View {
        Button(action: showsStop ? onStop : onSend) {
            AppSymbol(
                showsStop ? "stop.fill" : "arrow.up",
                size: showsStop ? controls.stopIconSize : controls.controlIconSize
            )
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(AppTheme.primaryControlForeground(colorScheme))
                .frame(width: controls.sendDiameter, height: controls.sendDiameter)
                .background(
                    AppTheme.primaryControlBackground(colorScheme).opacity(sendBackgroundOpacity),
                    in: Circle()
                )
                .frame(width: controls.touchTarget, height: controls.touchTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!sendEnabled)
        .contextMenu {
            if !showsStop, !isBusy, canSend, draft.canAttemptSend, !alternativeDeliveries.isEmpty {
                Button(String(localized: "排队"), systemImage: "text.badge.plus", action: onSend)
                ForEach(alternativeDeliveries, id: \.self) { delivery in
                    Button(delivery == .steer ? String(localized: "引导当前任务") : String(localized: "打断并发送"),
                           systemImage: delivery == .steer ? "arrow.turn.down.right" : "bolt") {
                        onSendWith(delivery)
                    }
                }
            }
        }
        .accessibilityLabel(sendAccessibilityLabel)
        .accessibilityHint(draft.isComposing ? String(localized: "请先确认输入法候选文字") : "")
        .accessibilityIdentifier("chat.composer.send")
    }

    private var sendEnabled: Bool {
        !isBusy && (showsStop ? canStop : canSend && draft.canAttemptSend)
    }

    private var sendBackgroundOpacity: Double {
        sendEnabled ? 1 : 0.42
    }

    private var sendAccessibilityLabel: String {
        if showsStop { return String(localized: "停止生成") }
        if queueMode && isStreaming { return String(localized: "排队") }
        return String(localized: "发送消息")
    }

    private var showsStop: Bool { isStreaming && !(queueMode && draft.hasSendableContent) }

    private var goalDraftTag: some View {
        HStack(spacing: 4) {
            Label {
                Text(String(localized: "目标"))
            } icon: {
                AppSymbol("target", size: 14)
            }
            .font(.caption.weight(.medium))

            Button(action: onCancelGoalDraft) {
                AppSymbol("xmark", size: 16)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "退出目标输入"))
            .accessibilityIdentifier("chat.composer.goal.cancel")
        }
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .background(Color.secondary.opacity(0.10), in: Capsule())
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var attachmentTray: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(draft.attachments) { attachment in
                    ChatComposerAttachment(attachment: attachment) {
                        draft.attachments.removeAll { $0.id == attachment.id }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, 12)
        .padding(.top, 12)
    }
}
