import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Both New Session and existing sessions use the same persistent editor and
/// picker hosts. Only the commit action and capability facts differ.
struct ChatComposerDock: View {
    @Bindable var draft: ComposerDraft
    let maximumEditorHeight: CGFloat
    let controls: ChatControlMetrics
    let options: ComposerOptionsController
    let availableHeight: CGFloat
    var canSend = true
    var isStreaming = false
    var canStop = true
    var isBusy = false
    var placeholder = String(localized: "询问 Agents")
    var sessionChat: SessionChatModel?
    var takeoverBusy = false
    var onTakeoverChange: (Bool) -> Void = { _ in }
    let onSend: (String) async -> Void
    var onStop: () async -> Void = {}
    var onDraftChange: () -> Void = {}
    var onExpansionChange: (Bool) -> Void = { _ in }
    var queueMode = false
    var alternativeDeliveries: [V2MessageDelivery] = []
    var onSendWith: (String, V2MessageDelivery) async -> Void = { _, _ in }

    @State private var editor = ComposerEditorController()
    @State private var photos: [PhotosPickerItem] = []
    @State private var attachmentError: String?
    @State private var isSending = false
    @State private var commandMenu = CommandMenuState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let sessionChat {
                CommandSuggestionPanel(chat: sessionChat, draft: draft, menu: $commandMenu)
            }
            ChatComposer(draft: draft, editor: editor, isStreaming: isStreaming,
                canSend: canSend, canStop: canStop,
                isBusy: isBusy || isSending || options.importCount > 0,
                optionsPresented: options.isPresented,
                optionsBusy: options.isApplying,
                placeholder: placeholder,
                maximumEditorHeight: maximumEditorHeight, controls: controls,
                onSend: send, onStop: { Task { await onStop() } },
                onOptions: toggleOptions,
                takeoverEnabled: sessionChat?.session.metadata?.takeover,
                canChangeTakeover: sessionChat?.canChangeTakeover == true && !takeoverBusy,
                onTakeoverChange: onTakeoverChange,
                goalDraftActive: sessionChat?.goalMode == true,
                onCancelGoalDraft: { sessionChat?.goalMode = false },
                onDraftChange: onDraftChange,
                onExpansionChange: onExpansionChange,
                queueMode: queueMode, alternativeDeliveries: alternativeDeliveries,
                onSendWith: { send($0) })
            if options.isPresented {
                Color.clear
                    .frame(height: options.reservedHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: sessionChat?.optionsRequest) { _, _ in openOptions() }
        .onChange(of: draft.isFocused) { _, focused in
            guard focused else { return }
            closeOptionsForEditing()
        }
        .frame(maxWidth: ChatControlMetrics.maximumContentWidth)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Color.clear.photosPicker(isPresented: pickerBinding(.photos), selection: $photos,
                    maxSelectionCount: max(1, 5 - draft.attachments.count), matching: .images)
                Color.clear.fileImporter(isPresented: pickerBinding(.files), allowedContentTypes: [.item],
                    allowsMultipleSelection: true, onCompletion: importFiles)
            }
        }
        .onChange(of: photos) { _, items in importPhotos(items) }
        .task(id: options.pendingPicker) { await presentPendingPicker() }
        .onDisappear {
            editor.finishEditing()
            draft.isFocused = false
            options.close()
        }
        .alert(String(localized: "无法添加附件"), isPresented: Binding(get: { attachmentError != nil }, set: { if !$0 { attachmentError = nil } })) {
            Button(String(localized: "好"), role: .cancel) { attachmentError = nil }
        } message: { Text(attachmentError ?? "") }
    }

    private func send() { send(nil) }

    private func send(_ delivery: V2MessageDelivery?) {
        guard !isSending, !isBusy, options.importCount == 0, canSend,
              !isStreaming || queueMode else { return }
        isSending = true
        Task { @MainActor in
            defer { isSending = false }
            guard let text = await editor.committedTextForSend() else { return }
            if let delivery { await onSendWith(text, delivery) } else { await onSend(text) }
        }
    }

    private var drawerAnimation: Animation? {
        ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)
    }

    private func toggleOptions() {
        guard !options.isApplying else { return }
        editor.finishEditing()
        draft.isFocused = false
        withAnimation(drawerAnimation) {
            if options.isPresented {
                options.close()
            } else {
                options.open(reserving: ComposerOptionsMetrics.compactHeight(for: availableHeight))
            }
        }
    }

    private func openOptions() {
        guard !options.isPresented, !options.isApplying else { return }
        editor.finishEditing()
        draft.isFocused = false
        withAnimation(drawerAnimation) {
            options.open(reserving: ComposerOptionsMetrics.compactHeight(for: availableHeight))
        }
    }

    private func closeOptionsForEditing() {
        guard options.isPresented else { return }
        withAnimation(drawerAnimation) {
            options.close()
        }
    }

    private func presentPendingPicker() async {
        guard let next = options.pendingPicker, !options.isPresented else { return }
        do {
            try await Task.sleep(for: .milliseconds(340))
        } catch {
            return
        }
        guard options.pendingPicker == next, !options.isPresented else { return }
        options.pendingPicker = nil
        options.picker = next
    }

    private func pickerBinding(_ value: ComposerAttachmentPicker) -> Binding<Bool> {
        Binding(
            get: { options.picker == value },
            set: { presented in
                if presented {
                    options.picker = value
                } else if options.picker == value {
                    options.picker = nil
                }
            }
        )
    }

    private func append(name: String, data: Data, mediaType: String) async {
        guard draft.isValid else { return }
        guard draft.attachments.count < 5 else { attachmentError = String(localized: "每条消息最多添加 5 个附件。"); return }
        guard !data.isEmpty else { attachmentError = String(localized: "文件为空。"); return }
        guard data.count <= 25 * 1024 * 1024 else { attachmentError = String(localized: "单个附件请控制在 25 MiB 以内。"); return }
        let preview = mediaType.hasPrefix("image/")
            ? await Task.detached(priority: .utility) { ChatImageThumbnail.make(data: data) }.value : nil
        guard draft.isValid, draft.attachments.count < 5 else { return }
        draft.attachments.append(ChatAttachment(name: name, data: data, mediaType: mediaType, previewData: preview))
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        options.importCount += 1
        Task { @MainActor in
            defer { options.importCount -= 1; photos = [] }
            for item in items {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                    let type = item.supportedContentTypes.first ?? .jpeg
                    await append(name: "Photo-\(UUID().uuidString.prefix(8)).\(type.preferredFilenameExtension ?? "jpg")",
                           data: data, mediaType: type.preferredMIMEType ?? "image/jpeg")
                } catch { attachmentError = error.localizedDescription }
            }
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            options.importCount += 1
            Task { @MainActor in
                defer { options.importCount -= 1 }
                for url in urls.prefix(5) {
                    do {
                        let file = try await Task.detached(priority: .userInitiated) { try ImportedChatFile.read(url) }.value
                        await append(name: file.name, data: file.data, mediaType: file.mediaType)
                    } catch { attachmentError = error.localizedDescription }
                }
                if urls.count > 5 { attachmentError = String(localized: "每条消息最多添加 5 个附件。") }
            }
        } catch { attachmentError = error.localizedDescription }
    }
}

nonisolated private struct ImportedChatFile: Sendable {
    let name: String
    let data: Data
    let mediaType: String

    static func read(_ url: URL) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        // Bound the read even when the document provider has no file-size metadata.
        let data = try handle.read(upToCount: 25 * 1024 * 1024 + 1) ?? Data()
        let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
        return Self(name: url.lastPathComponent, data: data, mediaType: type?.preferredMIMEType ?? "application/octet-stream")
    }
}
