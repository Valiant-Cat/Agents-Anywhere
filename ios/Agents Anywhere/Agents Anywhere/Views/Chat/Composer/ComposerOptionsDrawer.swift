import SwiftUI

private struct ComposerDrawerBottomInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var composerDrawerBottomInset: CGFloat {
        get { self[ComposerDrawerBottomInsetKey.self] }
        set { self[ComposerDrawerBottomInsetKey.self] = newValue }
    }
}

enum ComposerAttachmentPicker: Hashable {
    case photos
    case files
}

@MainActor @Observable
final class ComposerOptionsController {
    var isPresented = false
    var reservedHeight: CGFloat = 0
    var isApplying = false
    var picker: ComposerAttachmentPicker?
    var pendingPicker: ComposerAttachmentPicker?
    var importCount = 0

    func open(reserving height: CGFloat) {
        pendingPicker = nil
        reservedHeight = max(0, height)
        isPresented = true
    }

    func close() {
        pendingPicker = nil
        reservedHeight = 0
        isApplying = false
        isPresented = false
    }

    func requestPicker(_ next: ComposerAttachmentPicker) {
        pendingPicker = next
        reservedHeight = 0
        isPresented = false
    }
}

enum ComposerOptionsMetrics {
    static func compactHeight(for availableHeight: CGFloat) -> CGFloat {
        guard availableHeight > 0 else { return 300 }
        let desired = min(340, max(260, availableHeight * 0.40))
        return min(desired, max(200, availableHeight * 0.62))
    }

    static func expandedHeight(for availableHeight: CGFloat) -> CGFloat {
        max(compactHeight(for: availableHeight), availableHeight - 8)
    }

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)
    }
}

/// A composer-anchored bottom sheet. Its compact position sits below the
/// composer; dragging upward raises it over the composer and toward full height.
struct ComposerOptionsDrawer: View {
    let availableHeight: CGFloat
    @Bindable var settings: ConversationSettings
    @Bindable var options: ComposerOptionsController
    let onPhotos: () -> Void
    let onFiles: () -> Void
    var canAttach = true
    var canSelectModel = true
    var canSelectPermission = true
    var isLoading = false
    var loadingError: String?
    var onReload: () async -> Void = {}
    var onApply: () async -> Bool = { true }
    var applyError: () -> String? = { nil }
    var sessionChat: SessionChatModel?

    @State private var page: Page?
    @State private var pendingTakeover: Bool?
    @State private var showsApplyError = false
    @State private var expandedModelID: String?
    @State private var isExpanded = false
    @State private var dragTranslation: CGFloat = 0
    @State private var isDragging = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.composerDrawerBottomInset) private var bottomSafeAreaInset

    private enum Page: Equatable {
        case models
        case permissions

        var title: String {
            switch self {
            case .models: String(localized: "模型")
            case .permissions: String(localized: "权限")
            }
        }
    }

    private var compactHeight: CGFloat {
        ComposerOptionsMetrics.compactHeight(for: availableHeight)
    }

    private var expandedHeight: CGFloat {
        ComposerOptionsMetrics.expandedHeight(for: availableHeight)
    }

    var body: some View {
        let baseHeight = isExpanded ? expandedHeight : compactHeight
        let drawerHeight = options.isPresented
            ? resolvedHeight(for: dragTranslation, base: baseHeight)
            : 0
        let expansion = drawerHeight <= compactHeight
            ? 0
            : min(1, (drawerHeight - compactHeight) / max(1, expandedHeight - compactHeight))
        let bottomBleed = max(0, bottomSafeAreaInset) * expansion
        let bottomGap = 10 * (1 - expansion)
        let cardHeight = max(0, drawerHeight - bottomGap + bottomBleed)
        let horizontalGap = 12 * (1 - expansion)
        let topRadius = 28 - 6 * expansion
        let bottomRadius = 20 * (1 - expansion)
        let shape = drawerShape(topRadius: topRadius, bottomRadius: bottomRadius)

        ZStack(alignment: .bottom) {
            if options.isPresented, expansion > 0.01 {
                Color.black
                    .opacity(Double(expansion) * (colorScheme == .dark ? 0.34 : 0.18))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: closeDrawer)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }

            drawerCard(height: cardHeight, shape: shape, bottomContentInset: bottomBleed)
                .padding(.horizontal, horizontalGap)
                .padding(.bottom, bottomGap)
                .offset(y: bottomBleed)
                .frame(maxWidth: ChatControlMetrics.maximumContentWidth, alignment: .bottom)
                .opacity(options.isPresented && cardHeight > 0.5 ? 1 : 0)
                .allowsHitTesting(options.isPresented && cardHeight > 0.5)
                .accessibilityHidden(!options.isPresented || cardHeight <= 0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(options.isPresented)
        .onChange(of: options.isPresented) { _, presented in
            if presented {
                resetForPresentation()
            } else {
                resetAfterDismissal()
            }
        }
        .onChange(of: compactHeight) { _, next in
            guard options.isPresented, !isDragging else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                options.reservedHeight = next
            }
        }
        .task(id: "\(options.isPresented):\(canSelectModel):\(canSelectPermission)") {
            guard options.isPresented else { return }
            await onReload()
        }
        .modifier(SessionTakeoverConfirmation(
            pending: $pendingTakeover,
            isDsh: sessionChat?.isDsh ?? false
        ) { enabled in
            if let chat = sessionChat {
                _ = await chat.setTakeover(enabled)
            }
        })
        .alert(String(localized: "无法更改设置"), isPresented: $showsApplyError) {
            Button(String(localized: "好"), role: .cancel) {}
        } message: {
            Text(applyError() ?? String(localized: "当前设置未保存，请稍后重试。"))
        }
    }

    private func drawerCard(
        height: CGFloat,
        shape: UnevenRoundedRectangle,
        bottomContentInset: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            header
            Divider()
                .opacity(0.35)
                .padding(.horizontal, 16)
            pageContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.bottom, bottomContentInset)
        }
        .frame(maxWidth: .infinity)
        .frame(height: max(0, height), alignment: .top)
        .background { drawerSurface(shape: shape) }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(AppTheme.secondaryControlStroke(colorScheme), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16),
            radius: 26,
            y: 12
        )
        .contentShape(shape)
        .disabled(options.isApplying)
        .accessibilityIdentifier("chat.options.drawer")
        .accessibilityAddTraits(.isModal)
    }

    private func drawerSurface(shape: UnevenRoundedRectangle) -> some View {
        let tint = colorScheme == .dark ? Color(white: 0.13) : Color.white
        let fillOpacity = reduceTransparency || contrast == .increased ? 1.0 : 0.92
        return shape
            .fill(.ultraThinMaterial)
            .overlay {
                shape.fill(tint.opacity(fillOpacity))
            }
    }

    private func drawerShape(topRadius: CGFloat, bottomRadius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius,
            topTrailingRadius: topRadius,
            style: .continuous
        )
    }

    private var header: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.34))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
                .padding(.bottom, 3)

            ZStack {
                Text(page?.title ?? String(localized: "对话选项"))
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 52)

                HStack(spacing: 0) {
                    if page != nil {
                        Button(action: goBack) {
                            Image(systemName: "chevron.left")
                                .font(.body.weight(.semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "返回"))
                    }

                    Spacer()

                    if isExpanded {
                        Button(action: closeDrawer) {
                            AppSymbol("xmark", size: 18)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "关闭"))
                        .accessibilityIdentifier("chat.options.close")
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(height: 44)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(dragGesture)
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .models:
            models
        case .permissions:
            permissions
        case nil:
            rootContent
        }
    }

    private var rootContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    attachmentTile(
                        String(localized: "照片"),
                        icon: "photo.on.rectangle",
                        action: onPhotos
                    )
                    attachmentTile(
                        String(localized: "文件"),
                        icon: "doc",
                        action: onFiles
                    )
                }
                .disabled(!canAttach)
                .opacity(canAttach ? 1 : 0.5)

                if !canAttach {
                    Text(String(localized: "当前运行状态不支持添加附件"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if isLoading {
                    ProgressView(String(localized: "加载对话选项…"))
                }

                if let loadingError {
                    VStack(spacing: 8) {
                        Text(loadingError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(String(localized: "重新加载")) {
                            Task { await onReload() }
                        }
                    }
                }

                VStack(spacing: 0) {
                    optionButton(
                        title: String(localized: "dashboard.new.modelAndReasoning"),
                        icon: "sparkles",
                        value: pendingLabel(settings.modelLabel, scope: .model),
                        disabled: isLoading || !canSelectModel || settings.catalog.models.isEmpty
                    ) {
                        open(.models)
                    }

                    Divider().padding(.leading, 52)

                    optionButton(
                        title: String(localized: "权限"),
                        icon: "checkmark.shield",
                        value: pendingLabel(settings.permissionLabel, scope: .permission),
                        disabled: isLoading || !canSelectPermission || settings.catalog.permissions.isEmpty
                    ) {
                        open(.permissions)
                    }
                }
                .background { ComposerOptionSurface() }

                if let chat = sessionChat, let meta = chat.session.metadata {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Binding(
                            get: { meta.takeover },
                            set: { pendingTakeover = $0 }
                        )) {
                            Label(String(localized: "接管会话"), appSymbol: "hand.raised")
                        }
                        .toggleStyle(.switch)
                        .tint(nil)
                        .accentColor(nil)
                        .disabled(!chat.canChangeTakeover)

                        Text(meta.takeover
                            ? String(localized: "已开启，可从 Agents Anywhere 继续操作。")
                            : String(localized: "只读模式，开启接管后可以继续发送消息。"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        if let error = chat.takeoverError {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if chat.takeoverUncertain || !chat.session.runtime.isFresh {
                            Button(String(localized: "刷新接管状态")) {
                                Task { await chat.refreshTakeover() }
                            }
                            .font(.footnote)
                            .disabled(chat.isWorking || chat.session.network.availability == .offline)
                        }
                    }
                    .padding(14)
                    .background { ComposerOptionSurface() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func attachmentTile(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                AppSymbol(icon, size: 24)
                    .foregroundStyle(.primary)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 82)
            .background { ComposerOptionSurface() }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(
            title == String(localized: "照片") ? "chat.options.photos" : "chat.options.files"
        )
    }

    private func optionButton(
        title: String,
        icon: String,
        value: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            optionRow(title, icon: icon, value: value)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func optionRow(_ title: String, icon: String, value: String) -> some View {
        HStack(spacing: 14) {
            AppSymbol(icon, size: 20).frame(width: 23)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            AppSymbol("chevron.right", size: 14).foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var models: some View {
        List {
            ForEach(settings.catalog.modelSections) { section in
                Section {
                    ForEach(section.models) { model in
                        modelRow(model, title: section.rowTitle(model))
                    }
                } header: {
                    if let title = section.title { Text(title) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .disabled(isLoading || !canSelectModel)
    }

    @ViewBuilder private func modelRow(_ model: ChatModelOption, title: String) -> some View {
        if model.reasoning.isEmpty {
            InlineSelectionButton(
                title: title,
                detail: detail(model.option),
                isSelected: settings.modelID == model.id
            ) {
                apply { settings.selectModel(model.id) }
            }
            .disabled(!model.option.isEnabled)
        } else {
            InlineSelectionGroup(
                title: title,
                detail: detail(model.option),
                isSelected: settings.modelID == model.id,
                isExpanded: Binding(
                    get: { expandedModelID == model.id },
                    set: { expandedModelID = $0 ? model.id : nil }
                )
            ) {
                Text(String(localized: "思考强度"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                ForEach(model.reasoning) { option in
                    InlineSelectionButton(
                        title: option.title,
                        detail: detail(option),
                        isSelected: settings.modelID == model.id && settings.reasoningID == option.id
                    ) {
                        apply {
                            settings.selectModel(model.id, reasoning: option.id)
                        }
                    }
                    .disabled(!option.isEnabled)
                }
            }
            .disabled(!model.option.isEnabled)
        }
    }

    private var permissions: some View {
        List {
            Section {
                ForEach(settings.catalog.permissions) { option in
                    InlineSelectionButton(
                        title: option.title,
                        detail: detail(option),
                        isSelected: settings.permissionID == option.id
                    ) {
                        apply { settings.selectPermission(option.id) }
                    }
                    .disabled(!option.isEnabled)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .disabled(isLoading || !canSelectPermission)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                guard !options.isApplying else { return }
                isDragging = true
                dragTranslation = value.translation.height
                let base = isExpanded ? expandedHeight : compactHeight
                let height = resolvedHeight(for: dragTranslation, base: base)
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    options.reservedHeight = min(compactHeight, max(0, height))
                }
            }
            .onEnded { value in
                guard !options.isApplying else { return }
                isDragging = false
                let base = isExpanded ? expandedHeight : compactHeight
                let projected = base - value.predictedEndTranslation.height
                let closeThreshold = compactHeight * 0.58
                let expandThreshold = compactHeight + (expandedHeight - compactHeight) * 0.30

                if projected < closeThreshold {
                    closeDrawer()
                } else {
                    let shouldExpand = projected > expandThreshold
                    withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
                        isExpanded = shouldExpand
                        dragTranslation = 0
                        options.reservedHeight = compactHeight
                    }
                }
            }
    }

    private func resolvedHeight(for translation: CGFloat, base: CGFloat) -> CGFloat {
        let raw = base - translation
        if raw > expandedHeight {
            return expandedHeight + (raw - expandedHeight) * 0.16
        }
        if raw < 72 {
            return max(48, 72 + (raw - 72) * 0.18)
        }
        return raw
    }

    private func open(_ next: Page) {
        guard !options.isApplying else { return }
        withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
            page = next
            isExpanded = true
        }
    }

    private func goBack() {
        guard !options.isApplying else { return }
        withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
            page = nil
            isExpanded = false
        }
    }

    private func closeDrawer() {
        guard !options.isApplying else { return }
        withAnimation(ComposerOptionsMetrics.animation(reduceMotion: reduceMotion)) {
            dragTranslation = 0
            isExpanded = false
            options.close()
        }
    }

    private func resetForPresentation() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            page = nil
            pendingTakeover = nil
            showsApplyError = false
            expandedModelID = nil
            isExpanded = false
            dragTranslation = 0
            isDragging = false
        }
    }

    private func resetAfterDismissal() {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            page = nil
            pendingTakeover = nil
            showsApplyError = false
            expandedModelID = nil
            isExpanded = false
            dragTranslation = 0
            isDragging = false
        }
    }

    private func pendingLabel(_ value: String, scope: V2RuntimeSelectionScope) -> String {
        guard sessionChat?.pendingSelectionScopes.contains(scope) == true else { return value }
        return "\(value) · \(String(localized: "下一轮生效"))"
    }

    private func detail(_ option: CatalogOption) -> String {
        option.isEnabled ? option.detail : option.disabledReason ?? option.detail
    }

    private func apply(_ selection: () -> Bool) {
        guard !options.isApplying, selection() else { return }
        options.isApplying = true
        Task { @MainActor in
            let accepted = await onApply()
            options.isApplying = false
            if accepted {
                closeDrawer()
            } else {
                showsApplyError = true
            }
        }
    }
}

/// The drawer uses fill contrast to distinguish its tiles and rows from the
/// translucent sheet surface.
private struct ComposerOptionSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let dark = colorScheme == .dark
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill((dark ? Color(white: 0.18) : Color.white)
                .opacity(reduceTransparency || contrast == .increased ? 1 : 0.94))
    }
}
