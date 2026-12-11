import SwiftUI

/// 保持编辑器身份不变，仅重新排列左侧操作栏、编辑器与右侧控制组。
struct ComposerLayout: Layout {
    let expanded: Bool
    let maximumEditorHeight: CGFloat
    let controls: ChatControlMetrics

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(1, proposal.width ?? 350)
        let textHeight = editorHeight(width: width, subviews: subviews)
        let expandedHeight = controls.textInset + textHeight + controls.textToActions
            + controls.touchTarget + controls.expandedBottomInset
        return CGSize(width: width, height: expanded ? expandedHeight : controls.diameter)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let button = controls.touchTarget
        let inset = expanded ? controls.expandedBottomInset : controls.collapsedInset
        let buttonY = expanded ? bounds.maxY - inset - button : bounds.midY - button / 2
        let trailingWidth = trailingControlsWidth(in: bounds.width, subviews: subviews)
        let leadingWidth = button
        subviews[0].place(at: CGPoint(x: bounds.minX + inset, y: buttonY), proposal: .init(width: leadingWidth, height: button))
        subviews[2].place(at: CGPoint(x: bounds.maxX - inset - trailingWidth, y: buttonY),
                          proposal: .init(width: trailingWidth, height: button))
        let textHeight = editorHeight(width: bounds.width, subviews: subviews)
        let textX = expanded ? controls.textInset : inset + button + controls.collapsedTextGap
        subviews[1].place(
            at: CGPoint(x: bounds.minX + textX, y: expanded ? bounds.minY + controls.textInset : bounds.midY - textHeight / 2),
            proposal: .init(width: editorWidth(in: bounds.width, subviews: subviews), height: textHeight)
        )
    }

    private func editorWidth(in width: CGFloat, subviews: Subviews) -> CGFloat {
        guard !expanded else { return max(1, width - controls.textInset * 2) }
        let controlsWidth = controls.touchTarget + trailingControlsWidth(in: width, subviews: subviews)
        return max(1, width - controlsWidth - controls.collapsedInset * 2 - controls.collapsedTextGap * 2)
    }

    private func trailingControlsWidth(in width: CGFloat, subviews: Subviews) -> CGFloat {
        let button = controls.touchTarget
        let available = max(button, width - controls.textInset * 2 - button - 8)
        let measured = subviews[2].sizeThatFits(.init(width: nil, height: button)).width
        return min(max(button, ceil(measured)), available)
    }

    private func editorHeight(width: CGFloat, subviews: Subviews) -> CGFloat {
        min(maximumEditorHeight, subviews[1].sizeThatFits(.init(width: editorWidth(in: width, subviews: subviews), height: nil)).height)
    }
}
