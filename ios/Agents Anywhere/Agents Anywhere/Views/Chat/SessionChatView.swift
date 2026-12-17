import SwiftUI
import QuickLook

struct SessionChatView: View, Equatable {
    @StateObject private var storage: StableViewModel<SessionChatModel>
    private var model: SessionChatModel { storage.value }
    private let sessionIdentity: V2SessionModel
    let deviceName: String?
    let onMenu: () -> Void
    @State private var sheet: SessionSheet?
    @State private var expandedNoticeID: String?
    private let fileService: V2WorkspaceFilesService
    private let detailService: V2SessionDetailService
    private enum SessionSheet: Identifiable {
        case notices, details, files, preview(SessionFileReference, root: String? = nil)
        var id: String { switch self { case .notices: "notices"; case .details: "details"; case .files: "files"; case .preview(let reference, let root): "file:\(root ?? ""):\(reference.id)" } }
    }
    @State private var previewURL: URL?
    @State private var previewDirectory: URL?
    @State private var isDownloading = false
    @State private var toasts = ChatToastStore()
    @State private var pendingTakeover: Bool?
    @State private var confirmingNativeContinue = false
    @State private var hasStartedLoading = false
    @State private var takeoverBusy = false
    @State private var composerExpanded: Bool
    @State private var hasObservedComposerExpansion = false
    @State private var composerOptions = ComposerOptionsController()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var bodyLineHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .footnote) private var takeoverPillHeight: CGFloat = 32

    init(session: V2SessionModel, services: V2ClientServices, deviceName: String?,
         onMenu: @escaping () -> Void) {
        _storage = StateObject(wrappedValue: StableViewModel {
            let chat = SessionChatModel(session: session, repository: services.sessionRepository, attachments: services.attachments,
                files: services.workspaceFiles, workflowAPI: services.runtimeWorkflows)
            chat.onEditCreation = { [weak services, weak session] pending in
                if let session { services?.editCreation(session, pending: pending) }
            }
            chat.onDiscardCreation = { [weak services] in services?.discardCreation(session.id) }
            return chat
        })
        sessionIdentity = session
        self.deviceName = deviceName
        fileService = services.workspaceFiles; detailService = services.sessionDetail
        self.onMenu = onMenu
        _composerExpanded = State(initialValue: session.composer.isExpanded)
    }
    private var controls: ChatControlMetrics { .init(bodyLineHeight: bodyLineHeight) }
    private var session: V2SessionModel { model.session }
    private var requiresTakeover: Bool { session.metadata?.takeover == false }
    // Sidebar motion changes the containing card, not the session. Observable
    // model changes and real size/environment changes still update this subtree.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sessionIdentity === rhs.sessionIdentity && lhs.deviceName == rhs.deviceName
    }
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    // Keep the timeline out of the hierarchy until its first
                    // snapshot is ready. The dock is a real sibling below it, so
                    // expanding the composer shrinks the timeline viewport instead
                    // of floating over the last messages.
                    Group {
                        if model.isOpeningReady {
                            ChatTimelineView(model: model,
                                onAttachment: openAttachment, onFile: openFile)
                                .overlay {
                                    if model.timeline.rows.isEmpty && model.timeline.pendingMessages.isEmpty && session.planning?.draft == nil && session.planning?.proposal == nil {
                                        VStack(spacing: 12) {
                                            Text(String(localized: "在这里继续你的任务")).foregroundStyle(.secondary)
                                        }.allowsHitTesting(false)
                                    }
                                }
                        } else {
                            SessionChatOpeningView(error: model.openingError, controls: controls) {
                                Task { await model.prepareOpening() }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if model.isOpeningReady {
                        sessionDock(availableHeight: geometry.size.height)
                    }
                }
                if model.isOpeningReady {
                    ComposerOptionsDrawer(
                        availableHeight: geometry.size.height,
                        settings: model.settings,
                        options: composerOptions,
                        onPhotos: { requestAttachmentPicker(.photos) },
                        onFiles: { requestAttachmentPicker(.files) },
                        canAttach: model.canAttach
                            && session.composer.attachments.count < 5
                            && composerOptions.importCount == 0,
                        canSelectModel: session.runtime.allows("catalog.model"),
                        canSelectPermission: session.runtime.allows("catalog.permission"),
                        isLoading: model.isLoadingSettings,
                        loadingError: model.settingsError,
                        onReload: model.loadSettings,
                        onApply: model.applySettings,
                        applyError: { model.settingsError },
                        sessionChat: model
                    )
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: composerExpanded)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    // Metadata can arrive after history. Transient controls
                    // float below the header instead of resizing its inset.
                    if model.isOpeningReady && requiresTakeover {
                        takeoverPill.frame(maxWidth: .infinity, alignment: .center)
                    }
                    ChatErrorToasts(store: toasts, isRetrying: session.isLoading, onRetry: { _ in await session.refresh() })
                    if model.isOpeningReady, let success = model.commandSuccess {
                        CommandSuccessToast(feedback: success) { model.commandSuccess = nil }
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }.padding(.top, 8)
            }
        }
        .modifier(ChatPageToolbar(title: session.metadata?.title ?? String(localized: "会话"),
            subtitle: [session.metadata?.runtimeName ?? session.metadata?.runtime ?? String(localized: "Agent"),
                deviceName ?? session.metadata?.connectorId].compactMap { $0 }.joined(separator: " · "),
            status: model.headerStatus, alignsTitleLeading: true, onMenu: onMenu))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { sheet = .files } label: { AppSymbol("folder") }
                    .accessibilityLabel(String(localized: "文件管理"))
                    .disabled(session.metadata?.cwd?.isEmpty != false)
                Menu {
                    Button(String(localized: "会话详情与导出"), systemImage: "info.circle") { sheet = .details }
                    Button(String(localized: "复制会话 ID"), systemImage: "number") { UIPasteboard.general.string = session.id }
                } label: { AppSymbol("ellipsis") }
                .accessibilityLabel(String(localized: "会话菜单"))
            }
        }
        .modifier(SessionTakeoverConfirmation(pending: $pendingTakeover, isDsh: model.isDsh) { enabled in
            await setTakeover(enabled)
        })
        .alert(String(localized: "继续任务"), isPresented: $confirmingNativeContinue) {
            Button(String(localized: "已退出 CLI，继续任务")) { Task { await model.continueNativeTask() } }
            Button(String(localized: "取消"), role: .cancel) {}
        } message: {
            Text(String(localized: "将保留原生会话身份并写回后续历史。请先退出 CLI 中对应会话，继续期间不要在 CLI 同时打开它。"))
        }
        .completionFeedback(trigger: model.isRunning) { wasRunning, isRunning in
            wasRunning && !isRunning && model.isOpeningReady && session.runtime.isFresh
                && session.runtime.state?.status == .idle
        }
        .sidebarDrawerSettledTask(id: hasStartedLoading) { settled in
            guard !hasStartedLoading, settled else { return }
            // Show feedback immediately, but let the drawer's completed
            // animation and the selection's final layout leave the main thread.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard !Task.isCancelled else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { hasStartedLoading = true }
        }
        .task(id: hasStartedLoading) {
            guard hasStartedLoading else { return }
            // Reattaching a loaded detail only resumes observation.
            await model.prepareOpening()
            guard !Task.isCancelled else { return }
            await model.timeline.run(sessionID: session.id, repository: model.repository)
        }
        .task(id: model.isOpeningReady) {
            guard model.isOpeningReady else { return }
            await model.refreshPlanning()
        }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .notices: SessionNoticesSheet(model: model, initialNoticeID: expandedNoticeID)
            case .details: SessionDetailsSheet(chat: model, service: detailService)
            case .files:
                if let meta = session.metadata, let cwd = meta.cwd {
                    WorkspaceFilesSheet(connectorId: meta.connectorId,
                        deviceName: deviceName ?? meta.connectorId,
                        workspace: V2DeviceWorkspace(path: cwd, name: String(localized: "会话文件"), sessionCount: 1, lastActiveAt: nil),
                        service: fileService, session: session)
                }
            case .preview(let reference, let root):
                if let meta = session.metadata {
                    WorkspaceFilePreviewSheet(connectorId: meta.connectorId, root: root ?? meta.cwd ?? ".", path: reference.path,
                        service: fileService, session: session, location: reference)
                }
            }
        }
        .environment(\.chatWorkspaceImageSource, session.metadata.map { meta in
            ChatWorkspaceImageSource(sessionID: session.id, connectorID: meta.connectorId,
                root: meta.cwd ?? ".", canRead: session.isValid && session.network.availability != .offline
                    && meta.connectorStatus == .online, service: fileService)
        })
        .environment(\.openURL, OpenURLAction { url in
            if let reference = SessionFileReference.reference(from: url) {
                if session.isValid { sheet = .preview(reference) }
                return .handled
            }
            return ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { _, url in if url == nil { cleanPreview() } }
        .onDisappear { if previewURL == nil { cleanPreview() } }
        .onChange(of: session.failure, initial: true) { _, failure in
            toasts.update(source: "session", failure: failure, canRetry: failure?.kind != .authentication)
        }
        .onChange(of: model.error, initial: true) { _, message in
            toasts.update(source: "operation", failure: message.map { V2ClientFailure(kind: .rejected, message: $0) })
        }
        .onChange(of: model.commandFailure) { _, feedback in
            // Each command failure is new, even when its text repeats a dismissed one.
            toasts.update(source: "command", failure: nil)
            toasts.update(source: "command", failure: feedback.map { V2ClientFailure(kind: .rejected, message: $0.message ?? "") }, title: feedback?.title)
        }
        .onChange(of: model.openingError, initial: true) { _, message in
            // A cold-open failure is already shown inline with Retry. Only a
            // background refresh failure over visible history needs a toast.
            let showsInline = message != nil && !model.timeline.hasPresentedSnapshot
            let failure: V2ClientFailure? = showsInline ? nil
                : message.map { V2ClientFailure(kind: .unavailable, message: $0) }
            toasts.update(source: "opening", failure: failure)
        }
    }

    private func sessionDock(availableHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            SessionInteractionDock(chat: model,
                onShowAll: { expandedNoticeID = $0; sheet = .notices })
                .traceChatLayout("interaction-dock")
            // 暂不展示 AA 持有会话时的状态卡片，保留状态和操作逻辑。
            if session.runtime.state?.metadata["nativeHistory"] == .bool(true)
                && !session.runtime.allows("session.close") {
                nativeHistoryControls
            }
            if session.runtime.state?.metadata["nativeHistory"] != .bool(true)
                && (canContinueNativeHistory || model.hasNativeRecovery) {
                agentRecoveryControls
            }
            if let target = model.planReviewTarget {
                SessionPlanReviewPanel(chat: model, target: target.state)
                    .id("\(target.state.epoch):\(target.id):\(target.state.review?.planId ?? ""):\(target.state.review?.planRevision ?? 0):\(target.state.review?.contentHash ?? "")")
            }
            SessionGoalPanel(chat:model)
            SessionMessageQueuePanel(chat: model)
            if model.planReviewTarget == nil {
                SessionRuntimeActivityView(chat: model)
            }
            ChatComposerDock(draft: session.composer,
                maximumEditorHeight: min(160, max(72, availableHeight * 0.30)), controls: controls,
                options: composerOptions, availableHeight: availableHeight,
                canSend: session.canSend || session.queueMode || ((model.goalMode || session.composer.text.hasPrefix("/goal")) && session.runtime.allows("session.goal")) || (V2PlanningCommand.parse(session.composer.text) != nil && session.runtime.allows("session.planning")),
                isStreaming: model.isRunning, canStop: session.runtime.allows("session.interrupt"),
                isBusy: model.isWorking, placeholder: requiresTakeover ? String(localized: "请先接管")
                    : session.queueMode && model.isRunning ? String(localized: "Agent 运行中，点发送排队，任务结束后自动发送")
                    : String(localized: "询问 Agents"),
                sessionChat: model,
                takeoverBusy: takeoverBusy, onTakeoverChange: { pendingTakeover = $0 },
                onSend: model.send, onStop: model.interrupt,
                onDraftChange: { model.repository.draftDidChange(sessionID: model.session.id) },
                onExpansionChange: composerExpansionChanged,
                queueMode: session.queueMode, alternativeDeliveries: model.alternativeDeliveries,
                onSendWith: { await model.send($0, delivery: $1) })
                .traceChatLayout("composer-dock")
                .frame(height: model.planReviewTarget == nil ? nil : 0)
                .clipped()
                .allowsHitTesting(model.planReviewTarget == nil)
                .accessibilityHidden(model.planReviewTarget != nil)
                .onChange(of: model.planReviewTarget?.id, initial: true) { _, target in
                    if target != nil {
                        session.composer.isFocused = false
                        withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
                            composerOptions.close()
                        }
                    }
                }
        }
        .frame(maxWidth: ChatControlMetrics.maximumContentWidth).frame(maxWidth: .infinity)
    }

    private func requestAttachmentPicker(_ picker: ComposerAttachmentPicker) {
        guard !composerOptions.isApplying else { return }
        withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
            composerOptions.requestPicker(picker)
        }
    }

    private func composerExpansionChanged(_ expanded: Bool) {
        if !hasObservedComposerExpansion {
            hasObservedComposerExpansion = true
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { composerExpanded = expanded }
        } else {
            composerExpanded = expanded
        }
    }

    private var nativeHistoryControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "原生历史")).font(.subheadline.weight(.medium))
            if let error = model.nativeHistoryError ?? session.runtime.state?.error?.errorDescription {
                Text(error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                Text(String(localized: "退出 CLI 中对应会话后可在 AA 继续；结束 AA 执行并等待释放后，可切回 CLI。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if model.nativeHistoryBusy { ProgressView() }
                if session.runtime.allows("session.close") {
                    Button(String(localized: "结束 AA 执行")) { Task { await model.endNativeTask() } }
                        .disabled(model.nativeHistoryBusy)
                } else {
                    Button(model.hasNativeRecovery ? String(localized: "查询恢复状态") : String(localized: "继续任务")) {
                        if model.hasNativeRecovery { Task { await model.continueNativeTask() } }
                        else { confirmingNativeContinue = true }
                    }.disabled(model.nativeHistoryBusy || (!canContinueNativeHistory && !model.hasNativeRecovery))
                }
            }.buttonStyle(.bordered)
        }.padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var agentRecoveryControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "执行者已断开")).font(.subheadline.weight(.medium))
            Text(model.nativeHistoryError ?? String(localized: "重新连接后可以继续这个会话，未确认的消息不会自动重发。"))
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                if model.nativeHistoryBusy { ProgressView() }
                Button(model.hasNativeRecovery ? String(localized: "查询恢复状态") : String(localized: "恢复会话")) {
                    Task { await model.continueNativeTask() }
                }.disabled(model.nativeHistoryBusy)
            }.buttonStyle(.bordered)
        }.padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var canContinueNativeHistory: Bool {
        guard session.runtime.isFresh, let capability = session.runtime.capabilities?.capability(id: "session.recover") else { return false }
        return capability.supported && capability.available && (capability.allowed || capability.unavailableReason == "session_not_taken_over")
    }

    private var takeoverPill: some View {
        Button {
            session.composer.isFocused = false
            pendingTakeover = true
        } label: {
            Label(String(localized: "接管会话以继续交互"), appSymbol: "hand.raised")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppTheme.primaryText(colorScheme))
                .padding(.horizontal, 14).frame(minHeight: takeoverPillHeight)
                .glassEffect(.regular.interactive(), in: .capsule)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(takeoverBusy || !model.canChangeTakeover)
        .accessibilityIdentifier("chat.session.takeover")
        .padding(.horizontal, 20).padding(.bottom, 4)
    }

    private func setTakeover(_ enabled: Bool) async {
        guard !takeoverBusy else { return }
        takeoverBusy = true
        defer { takeoverBusy = false }
        model.error = nil
        if !(await model.setTakeover(enabled)), let error = model.takeoverError {
            model.error = error
        }
    }

    private func openFile(_ path: String) {
        guard session.isValid, !path.isEmpty else { return }
        sheet = .preview(SessionFileReference.parse(path))
    }

    private func openAttachment(_ file: V2AttachmentContent) {
        if file.readsFromDevice, let path = file.devicePath { sheet = .preview(SessionFileReference(path: path), root: file.root); return }
        guard !isDownloading, let fileID = file.fileId else { return }
        isDownloading = true
        model.error = nil
        Task { @MainActor in
            defer { isDownloading = false }
            do {
                let data = try await model.download(fileID)
                guard session.isValid, sheet == nil else { return }
                cleanPreview()
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("aa-preview-\(UUID().uuidString)", isDirectory: true)
                let name = (file.name ?? String(localized: "Attachment")) as NSString
                let safeName = name.lastPathComponent.isEmpty ? String(localized: "Attachment") : name.lastPathComponent
                let url = directory.appendingPathComponent(safeName)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                previewDirectory = directory; previewURL = url
            } catch { model.error = error.localizedDescription }
        }
    }
    private func cleanPreview() {
        if let directory = previewDirectory { try? FileManager.default.removeItem(at: directory) }
        previewDirectory = nil
    }
}

/// Command success is transient, like the Web/Desktop toast; failures use the
/// dismissible error toasts instead.
private struct CommandSuccessToast: View {
    let feedback: CommandFeedback
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                AppSymbol("checkmark.circle", size: 14).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feedback.title).font(.subheadline.weight(.medium))
                    if let message = feedback.message, !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ChatControlMetrics.collapsedHorizontalInset)
        .accessibilityHint(String(localized: "轻点关闭"))
        .task(id: feedback.id) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { onDismiss() }
        }
    }
}
