import AppKit
import SwiftUI

struct NotchMetrics {
    let hasNotch: Bool
    let notchWidth: CGFloat
    let topInset: CGFloat
    let screenFrame: NSRect

    static func current() -> NotchMetrics {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return NotchMetrics(hasNotch: false, notchWidth: 0, topInset: 0, screenFrame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        }
        let safeTop = screen.safeAreaInsets.top
        let hasNotch = safeTop > 0

        var notchW: CGFloat = 180
        if hasNotch,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            let computed = rightArea.minX - leftArea.maxX
            if computed > 80 && computed < 340 {
                notchW = computed
            }
        }

        return NotchMetrics(
            hasNotch: hasNotch,
            notchWidth: hasNotch ? notchW : 0,
            topInset: safeTop,
            screenFrame: screen.frame
        )
    }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isMovable = false
        self.ignoresMouseEvents = false
    }
}

@MainActor
final class NotchWindowController: ObservableObject {
    @Published var isExpanded = false
    @Published var isHoveringWorkspace = false
    @Published var metrics: NotchMetrics = .current()

    private var panel: NotchPanel?
    private var collapseWorkItem: DispatchWorkItem?
    private var screenObserver: Any?

    private var collapsedSize: NSSize {
        if metrics.hasNotch {
            // Hugs the MacBook notch with compact left & right ears.
            return NSSize(width: max(metrics.notchWidth + 96, 268), height: max(metrics.topInset + 2, 34))
        }
        // Floating top-center pill on non-notch displays.
        return NSSize(width: 244, height: 34)
    }

    private let expandedSize = NSSize(width: 404, height: 364)

    func attach(bridge: CoreBridge) {
        metrics = .current()
        let initialFrame = frameFor(size: collapsedSize)
        let panel = NotchPanel(contentRect: initialFrame)

        let rootView = NotchView(controller: self, bridge: bridge)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        panel.contentView = hostingView
        panel.orderFrontRegardless()
        self.panel = panel

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reposition(animated: false)
            }
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            panel?.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func handleHover(_ hovering: Bool) {
        collapseWorkItem?.cancel()
        if hovering {
            expand()
        } else {
            let item = DispatchWorkItem { [weak self] in
                self?.collapse()
            }
            collapseWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: item)
        }
    }

    func toggleExpanded() {
        collapseWorkItem?.cancel()
        if isExpanded {
            collapse()
        } else {
            expand()
        }
    }

    func expand() {
        guard !isExpanded else { return }
        metrics = .current()
        // Expand the panel frame immediately so SwiftUI has room to spring open cleanly.
        panel?.setFrame(frameFor(size: expandedSize), display: true, animate: false)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            isExpanded = true
        }
    }

    func collapse() {
        guard isExpanded else { return }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            isExpanded = false
        }
        // Shrink the hit-test panel back to pill bounds after collapse settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak self] in
            guard let self, !self.isExpanded else { return }
            self.panel?.setFrame(self.frameFor(size: self.collapsedSize), display: true, animate: false)
        }
    }

    private func reposition(animated: Bool) {
        metrics = .current()
        let size = isExpanded ? expandedSize : collapsedSize
        panel?.setFrame(frameFor(size: size), display: true, animate: animated)
    }

    private func frameFor(size: NSSize) -> NSRect {
        let screen = metrics.screenFrame
        let x = screen.midX - (size.width / 2.0)
        let topOffset: CGFloat = metrics.hasNotch ? 0 : 28
        let y = screen.maxY - topOffset - size.height
        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }
}
