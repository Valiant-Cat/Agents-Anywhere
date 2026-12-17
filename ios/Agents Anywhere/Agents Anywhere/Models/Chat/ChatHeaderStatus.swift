import Foundation

/// Transient session feedback belongs to the header, outside message geometry.
enum ChatHeaderStatus: Equatable {
    case networkOffline, deviceOffline, connecting, reconnecting, syncing, working, waitingForResponse, stopping
    case information(String)

    var title: String {
        switch self {
        case .networkOffline: String(localized: "网络已断开")
        case .deviceOffline: String(localized: "设备离线")
        case .connecting: String(localized: "正在连接…")
        case .reconnecting: String(localized: "正在重连…")
        case .syncing: String(localized: "正在同步会话状态…")
        case .working: String(localized: "正在处理任务")
        case .waitingForResponse: String(localized: "等待回应")
        case .stopping: String(localized: "正在停止…")
        case .information(let message): message
        }
    }
    var detail: String {
        switch self {
        case .networkOffline: String(localized: "网络已断开，草稿和已加载的消息已保留")
        case .deviceOffline: String(localized: "设备离线，等待重新连接")
        default: title
        }
    }
    var symbol: String {
        switch self {
        case .networkOffline: "wifi.slash"
        case .deviceOffline: "desktopcomputer"
        case .connecting: "network"
        case .reconnecting: "arrow.clockwise"
        case .waitingForResponse: "hand.raised"
        default: "info.circle"
        }
    }
    var isProgress: Bool {
        switch self {
        case .connecting, .reconnecting, .syncing, .working, .stopping: true
        default: false
        }
    }
}

extension SessionChatModel {
    var headerStatus: ChatHeaderStatus? {
        if session.isLocalCreation { return nil }
        if session.network.availability == .offline || session.connection == .offline { return .networkOffline }
        if session.metadata?.connectorStatus == .offline { return .deviceOffline }
        switch session.connection {
        case .reconnecting:
            return .reconnecting
        case .connecting:
            return .connecting
        case .inactive, .failed:
            return nil
        case .offline, .connected:
            break
        }
        if isOpeningSyncing { return .syncing }
        if openingError != nil && !timeline.hasPresentedSnapshot { return nil }
        if !session.runtime.isFresh {
            // A decoding/action error is already a toast. It does not establish
            // an offline connection, nor justify showing stale runtime activity.
            return session.failure == nil ? .syncing : nil
        }
        if session.notices.notices.contains(where: { $0.blocks(session.id) })
            || session.runtime.state?.status == .waitingApproval { return .waitingForResponse }
        if session.runtime.state?.status == .stopping { return .stopping }
        if let reason = session.runtime.state?.statusReason, !reason.isEmpty { return .information(reason) }
        return nil
    }
}
