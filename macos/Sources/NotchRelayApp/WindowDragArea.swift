import AppKit
import SwiftUI

/// Transparent AppKit view that lets the user drag the HUD window from any non-interactive area.
/// A click without movement fires `onClick` (used by the collapsed pill to expand).
struct WindowDragArea: NSViewRepresentable {
    var onClick: (() -> Void)?

    func makeNSView(context: Context) -> DragView {
        let view = DragView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ nsView: DragView, context: Context) {
        nsView.onClick = onClick
    }

    final class DragView: NSView {
        var onClick: (() -> Void)?

        override var acceptsFirstResponder: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            let originBefore = window.frame.origin
            window.performDrag(with: event)
            if window.frame.origin == originBefore {
                onClick?()
            }
        }
    }
}
