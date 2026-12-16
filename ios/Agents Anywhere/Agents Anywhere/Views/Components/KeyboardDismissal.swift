#if canImport(UIKit)
import SwiftUI
import UIKit

extension View {
    /// Only the background takes the tap, leaving foreground controls and scrolling alone.
    func dismissComposerOnBackgroundTap(_ draft: ComposerDraft) -> some View {
        background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { draft.isFocused = false }
                .allowsHitTesting(draft.isFocused)
                .accessibilityHidden(true)
        }
    }

    /// Attach to the timeline's scroll view so taps on selectable text,
    /// tool-call controls and blank record space all finish composer editing.
    func dismissComposerOnTimelineTap(_ draft: ComposerDraft) -> some View {
        background {
            TimelineDismissTapInstaller(draft: draft)
        }
    }

    /// Dismiss the keyboard after a tap outside an editor. A drag is not a tap,
    /// so scrolling keeps the keyboard and its marked-text state intact.
    func dismissKeyboardOnTapOutside() -> some View {
        background(KeyboardDismissTapInstaller())
    }
}

private struct TimelineDismissTapInstaller: UIViewRepresentable {
    let draft: ComposerDraft

    func makeCoordinator() -> Coordinator {
        Coordinator(draft: draft)
    }

    func makeUIView(context: Context) -> InstallerView {
        InstallerView()
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        context.coordinator.draft = draft
        view.onNeedsAttachment = { [weak coordinator = context.coordinator, weak view] in
            guard let view else { return }
            coordinator?.attach(to: view.enclosingScrollView)
        }
        context.coordinator.attach(to: view.enclosingScrollView)
    }

    static func dismantleUIView(_ view: InstallerView, coordinator: Coordinator) {
        view.onNeedsAttachment = nil
        coordinator.detach()
    }

    final class InstallerView: UIView {
        var onNeedsAttachment: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onNeedsAttachment?()
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            false
        }

        var enclosingScrollView: UIScrollView? {
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView { return scrollView }
                ancestor = view.superview
            }
            return nil
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var draft: ComposerDraft
        private weak var scrollView: UIScrollView?
        private var tapRecognizer: UITapGestureRecognizer?

        init(draft: ComposerDraft) {
            self.draft = draft
        }

        func attach(to nextScrollView: UIScrollView?) {
            guard scrollView !== nextScrollView else { return }
            detach()
            guard let nextScrollView else { return }

            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            nextScrollView.addGestureRecognizer(recognizer)
            scrollView = nextScrollView
            tapRecognizer = recognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, draft.isFocused else { return }
            draft.isFocused = false
        }

        func detach() {
            if let tapRecognizer {
                tapRecognizer.view?.removeGestureRecognizer(tapRecognizer)
            }
            tapRecognizer = nil
            scrollView = nil
        }
    }
}

private struct KeyboardDismissTapInstaller: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        context.coordinator.attach(to: view.window)
    }

    static func dismantleUIView(_ view: InstallerView, coordinator: Coordinator) {
        view.onWindowChange = nil
        coordinator.attach(to: nil)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var window: UIWindow?
        private var tapRecognizer: UITapGestureRecognizer?

        func attach(to nextWindow: UIWindow?) {
            guard window !== nextWindow else { return }
            detach()
            guard let nextWindow else { return }

            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            nextWindow.addGestureRecognizer(recognizer)
            window = nextWindow
            tapRecognizer = recognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            !Self.isInsideTextInput(touch.view)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            window?.endEditing(true)
        }

        private func detach() {
            if let tapRecognizer {
                tapRecognizer.view?.removeGestureRecognizer(tapRecognizer)
            }
            tapRecognizer = nil
            window = nil
        }

        private static func isInsideTextInput(_ view: UIView?) -> Bool {
            var current = view
            while let candidate = current {
                if candidate is UITextField || candidate is UITextView {
                    return true
                }
                current = candidate.superview
            }
            return false
        }
    }

    final class InstallerView: UIView {
        var onWindowChange: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            false
        }
    }
}
#endif
