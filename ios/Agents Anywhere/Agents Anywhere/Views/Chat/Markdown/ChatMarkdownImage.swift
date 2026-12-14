import SwiftUI
import Textual

extension EnvironmentValues {
    @Entry var chatWorkspaceImageSource: ChatWorkspaceImageSource? = nil
}

struct ChatWorkspaceImageSource {
    let sessionID: String
    let connectorID: String
    let root: String
    let canRead: Bool
    let service: V2WorkspaceFilesService
}

/// Resolve an interactive attachment immediately. The image view owns loading,
/// retry and preview, with a reserved footprint while the network request runs.
nonisolated struct ChatImageLoader: AttachmentLoader {
    func attachment(for url: URL, text: String, environment: ColorEnvironmentValues) async throws -> ChatMarkdownImageAttachment {
        ChatMarkdownImageAttachment(url: url, description: text, colors: environment)
    }
}

nonisolated struct ChatMarkdownImageAttachment: Attachment {
    let url: URL
    let description: String
    let colors: ColorEnvironmentValues

    @MainActor var body: some View {
        ChatMarkdownImage(url: url, description: description, colors: colors)
            .textual.textSelectionExcluded()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, in environment: TextEnvironmentValues) -> CGSize {
        let width = min(420, proposal.width ?? 320)
        return CGSize(width: width, height: width * 0.75)
    }
}

private struct ChatMarkdownImage: View {
    let url: URL
    let description: String
    let colors: ColorEnvironmentValues
    @State private var attachment: AnyAttachment?
    @State private var failed = false
    @State private var retry = 0
    @State private var showsPreview = false
    @State private var loadedURL: URL?
    @State private var loadedSessionID: String?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.openURL) private var openURL
    @Environment(\.chatWorkspaceImageSource) private var workspaceSource

    var body: some View {
        Button {
            if attachment != nil {
                showsPreview = true
            } else if failed {
                retry += 1
            }
        } label: {
            Group {
                if let attachment {
                    attachment.body
                        .clipShape(.rect(cornerRadius: 16))
                        .contentShape(.rect(cornerRadius: 16))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    ZStack {
                        Color(uiColor: .secondarySystemBackground)
                        if failed {
                            Label(String(localized: "轻点重试预览"), appSymbol: "arrow.clockwise")
                                .font(.caption).foregroundStyle(.secondary).padding(12)
                        } else {
                            ProgressView().progressViewStyle(.circular)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(.rect(cornerRadius: 16))
                    .contentShape(.rect(cornerRadius: 16))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description.isEmpty ? String(localized: "查看图片") : description)
        .accessibilityIdentifier("markdown.imagePreview")
        .contextMenu {
            if let path = SessionFileReference.path(from: url), let link = SessionFileReference.link(path) {
                Button(String(localized: "文件预览"), appSymbol: "doc") { openURL(link) }
            }
        }
        .sheet(isPresented: $showsPreview) {
            if let attachment { ChatMarkdownImagePreview(attachment: attachment, title: description) }
        }
        .task(id: Request(url: url, retry: retry, colors: colorEnvironment,
            sessionID: workspaceSource?.sessionID, connectorID: workspaceSource?.connectorID,
            root: workspaceSource?.root, canRead: workspaceSource?.canRead ?? false)) {
            if loadedURL != url || loadedSessionID != workspaceSource?.sessionID {
                attachment = nil; loadedURL = url; loadedSessionID = workspaceSource?.sessionID
            }
            if attachment != nil { return }
            failed = false
            do {
                // 本机路径只能经当前会话的鉴权文件接口读取，不能交给 URLSession 直接访问。
                let file: WorkspaceDownloadedFile?
                if let path = SessionFileReference.path(from: url) {
                    guard let source = workspaceSource, source.canRead else {
                        throw URLError(.notConnectedToInternet)
                    }
                    file = try await source.service.download(connectorId: source.connectorID, root: source.root,
                        entry: V2WorkspaceEntry(name: (path as NSString).lastPathComponent,
                            path: path, type: "file", size: nil, modifiedAt: nil))
                } else {
                    file = nil
                }
                try Task.checkCancellation()
                let value = try await URLAttachmentLoader.image().attachment(for: file?.url ?? url, text: description,
                    environment: colorEnvironment)
                // 解码完成前保留临时文件，之后由文件所有者自动清理。
                withExtendedLifetime(file) {}
                try Task.checkCancellation()
                attachment = AnyAttachment(value)
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private var colorEnvironment: ColorEnvironmentValues {
        var value = colors
        value.colorScheme = colorScheme
        value.colorSchemeContrast = contrast
        return value
    }

    private struct Request: Equatable {
        let url: URL
        let retry: Int
        let colors: ColorEnvironmentValues
        let sessionID: String?
        let connectorID: String?
        let root: String?
        let canRead: Bool
    }
}
