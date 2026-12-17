import SwiftUI
import UIKit

struct SessionTimelineRow: View, Equatable {
    let row: ChatTimelineRowModel
    let chat: SessionChatModel
    let onAttachment: (V2AttachmentContent) -> Void
    var cwd: String?
    let disclosures: TimelineDisclosureState
    let onFile: (String) -> Void
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 22
    @State private var serverDeliveryIssue: String?

    /// Observation still re-evaluates this row when its own model changes; the
    /// comparison only stops sibling invalidations from reaching every row.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.row === rhs.row && lhs.chat === rhs.chat && lhs.cwd == rhs.cwd && lhs.disclosures === rhs.disclosures
    }

    var body: some View {
        Group {
            switch row.value.content {
            case let .message(message):
                let files = chat.session.attachmentPreviews.resolve(message.attachments, clientID: row.value.source["clientMessageId"]?.stringValue)
                if row.value.role == .user {
                    let failed = row.value.status == .failed
                    UserMessageBubble(
                        text: row.text,
                        attachments: files,
                        onAttachment: onAttachment,
                        loadThumbnail: chat.thumbnail,
                        delivery: failed ? .failed : .sent,
                        onDeliveryIssue: failed ? { serverDeliveryIssue = serverDeliveryReason(message) } : nil
                    )
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        markdown
                        if !files.isEmpty {
                            ChatMessageAttachments(files: files, onOpen: onAttachment, loadThumbnail: chat.thumbnail, alignment: .leading)
                        }
                        // Waiting feedback lives after the latest user turn and
                        // disappears once the assistant produces visible content.
                        if !row.value.isStreamingText {
                            if row.value.status == .interrupted || row.value.status == .cancelled {
                                Text(String(localized: "已停止生成")).font(.caption).foregroundStyle(.secondary)
                            }
                            if row.value.status == .failed { Text(String(localized: "生成未完成")).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            default:
                SessionTimelineEventView(row: row, cwd: cwd, disclosures: disclosures, onFile: onFile)

            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .traceChatLayout("row:\(row.id)", state: "generation=\(row.layoutGeneration), status=\(row.value.status.rawValue)")
        .confirmationDialog(
            serverDeliveryIssue ?? "",
            isPresented: Binding(
                get: { serverDeliveryIssue != nil },
                set: { if !$0 { serverDeliveryIssue = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(String(localized: "关闭"), role: .cancel) { serverDeliveryIssue = nil }
        }
        // Long presses belong to the text selection interaction inside the row.
        // A row-wide context menu would intercept them and highlight the item.
    }

    private var markdown: some View {
        ChatMarkdownView(text: row.text, isStreaming: row.isRevealing, resolvesFileReferences: true)
            .environment(\.chatLayoutTraceOwner, row.id)
            .id(row.layoutGeneration)
            .frame(minHeight: row.value.isStreamingText ? lineHeight : nil, alignment: .topLeading)
    }

    private func serverDeliveryReason(_ message: V2MessageContent) -> String {
        guard let error = message.raw["error"], error != .null else {
            return String(localized: "发送失败")
        }
        return error["message"]?.stringValue
            ?? error["code"]?.stringValue
            ?? error.readableText
    }
}

enum UserMessageDeliveryVisual: Equatable {
    case sent
    case sending
    case accepted
    case uncertain
    case failed
}

struct UserMessageBubble: View {
    let text: String
    var attachments: [ChatMessageAttachment] = []
    var onAttachment: (V2AttachmentContent) -> Void = { _ in }
    var loadThumbnail: (V2AttachmentContent) async throws -> Data? = { _ in nil }
    var delivery: UserMessageDeliveryVisual = .sent
    var onDeliveryIssue: (() -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 8) {
                if !attachments.isEmpty {
                    ChatMessageAttachments(files: attachments, onOpen: onAttachment, loadThumbnail: loadThumbnail)
                }
                if !text.isEmpty {
                    ChatSelectableText(text: text).font(.body)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 17).padding(.vertical, 12)
                        .background(colorScheme == .dark ? Color(white: 0.13) : Color(white: 0.94), in: .rect(cornerRadius: 24))
                }
            }
            .overlay(alignment: .bottomLeading) {
                // Delivery state occupies the existing leading gutter, so the
                // echo never changes text wrapping or attachment width.
                switch delivery {
                case .sending:
                    ProgressView().progressViewStyle(.circular).controlSize(.small)
                        .frame(width: 18, height: 44).offset(x: -26).accessibilityLabel(String(localized: "正在发送消息"))
                case .accepted:
                    Button(action: { onDeliveryIssue?() }) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
                            .frame(width: 24, height: 44)
                    }.buttonStyle(.plain).offset(x: -30).accessibilityLabel(String(localized: "等待会话同步确认"))
                case .uncertain:
                    Button(action: { onDeliveryIssue?() }) {
                        Image(systemName: "clock").foregroundStyle(.secondary).frame(width: 24, height: 44)
                    }.buttonStyle(.plain).offset(x: -30).accessibilityLabel(String(localized: "等待确认"))
                case .failed:
                    Button(action: { onDeliveryIssue?() }) {
                        AppSymbol("exclamationmark.circle").foregroundStyle(.red).frame(width: 24, height: 44)
                    }.buttonStyle(.plain).offset(x: -30).accessibilityLabel(String(localized: "查看发送问题"))
                case .sent:
                    EmptyView()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct PendingMessageRow: View {
    let pending: V2PendingMessage
    let chat: SessionChatModel
    let onAttachment: (V2AttachmentContent) -> Void
    let onDismiss: () -> Void
    @State private var confirmsDismiss = false
    var body: some View {
        UserMessageBubble(text: pending.content,
            attachments: chat.session.attachmentPreviews.resolve(pending.attachments.map(\.content), clientID: pending.id),
            onAttachment: onAttachment, loadThumbnail: chat.thumbnail, delivery: deliveryVisual,
            onDeliveryIssue: deliveryIssue == nil ? nil : { confirmsDismiss = true })
        .confirmationDialog(deliveryIssue ?? "", isPresented: $confirmsDismiss, titleVisibility: .visible) {
            if pending.delivery != .accepted {
                Button(String(localized: "返回编辑")) {
                    if chat.session.isLocalCreation { chat.onEditCreation?(pending) }
                    else { _ = chat.session.restoreDraft(from: pending) }
                }
            }
            Button(String(localized: "移除此发送记录")) {
                if chat.session.isLocalCreation { chat.onDiscardCreation?() } else { onDismiss() }
            }
            Button(String(localized: "取消"), role: .cancel) {}
        }
    }
    private var deliveryVisual: UserMessageDeliveryVisual {
        switch pending.delivery {
        case .sending: .sending
        case .accepted: .accepted
        case .confirmed, .queued: .sent
        case .uncertain: .uncertain
        case .rejected: .failed
        }
    }
    private var deliveryIssue: String? {
        switch pending.delivery {
        case .accepted: String(localized: "消息已提交，但会话记录还没有同步确认。若其他端始终没有这条消息，可以移除这条本地记录。")
        case .uncertain: String(localized: "发送结果尚未确认，草稿已保留。请先检查会话是否已收到消息；移除记录后再次发送可能产生重复消息。")
        case let .rejected(error): error.message
        default: nil
        }
    }
}

extension JSONValue {
    var readableText: String {
        if case let .string(value) = self { return value }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
