#if canImport(UIKit)
import SwiftUI
import UIKit

/// Keeps SwiftUI layout changes on the same duration and curve as the native
/// keyboard transition. Keyboard notifications arrive before SwiftUI commits
/// the focus-driven update, so the frame that expands the composer reads the
/// matching animation directly.
@MainActor
enum KeyboardAnimation {
    private(set) static var current: Animation? = .easeInOut(duration: 0.25)
    private static var observers: [NSObjectProtocol] = []

    static func install() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(
                forName: UIResponder.keyboardWillShowNotification,
                object: nil,
                queue: nil
            ) { notification in
                MainActor.assumeIsolated {
                    update(from: notification)
                }
            },
            center.addObserver(
                forName: UIResponder.keyboardWillHideNotification,
                object: nil,
                queue: nil
            ) { notification in
                MainActor.assumeIsolated {
                    update(from: notification)
                }
            },
            center.addObserver(
                forName: UIResponder.keyboardWillChangeFrameNotification,
                object: nil,
                queue: nil
            ) { notification in
                MainActor.assumeIsolated {
                    update(from: notification)
                }
            }
        ]
    }

    private static func update(from notification: Notification) {
        let info = notification.userInfo
        let duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?
            .doubleValue ?? 0.25
        let rawCurve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?
            .intValue ?? UIView.AnimationCurve.easeInOut.rawValue
        let curve = UIView.AnimationCurve(rawValue: rawCurve) ?? .easeInOut

        guard duration > 0.001 else {
            current = nil
            return
        }
        switch curve {
        case .easeIn:
            current = .easeIn(duration: duration)
        case .easeOut:
            current = .easeOut(duration: duration)
        case .linear:
            current = .linear(duration: duration)
        case .easeInOut:
            current = .easeInOut(duration: duration)
        @unknown default:
            current = .easeInOut(duration: duration)
        }
    }
}
#endif
