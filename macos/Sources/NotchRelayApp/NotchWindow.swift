import AppKit
import SwiftUI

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
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.isMovable = true
        self.isMovableByWindowBackground = true
        self.ignoresMouseEvents = false
    }
}

@MainActor
final class NotchWindowController: ObservableObject {
    @Published var isExpanded = false
    @Published var isPinned = false
    @Published var isHoveringWorkspace = false
    @Published private(set) var isTuckedInMenuBar = false

    private static let anchorXKey = "notchrelay.customAnchorX"
    private static let anchorYKey = "notchrelay.customAnchorY"
    private static let tuckedKey = "notchrelay.tuckedInMenuBar"

    private var panel: NotchPanel?
    private var collapseWorkItem: DispatchWorkItem?
    private var screenObserver: Any?
    private var moveObserver: Any?
    private var isProgrammaticMove = false
    private var customAnchorTopCenter: CGPoint?

    let collapsedSize = NSSize(width: 300, height: 34)
    private var measuredExpandedHeight: CGFloat = 392
    var expandedSize: NSSize {
        NSSize(width: 372, height: min(max(measuredExpandedHeight, 220), 760))
    }

    init() {
        loadSavedAnchor()
        isTuckedInMenuBar = UserDefaults.standard.bool(forKey: Self.tuckedKey)
    }

    func attach(bridge: CoreBridge) {
        let initialFrame = frameFor(size: collapsedSize)
        let panel = NotchPanel(contentRect: initialFrame)

        let rootView = NotchView(controller: self, bridge: bridge)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.isOpaque = false
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        panel.contentView = hostingView
        if isTuckedInMenuBar {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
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

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleUserWindowMove()
            }
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if isTuckedInMenuBar {
                setTucked(false)
            }
            panel?.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    // MARK: - Tuck into menu bar

    /// Hides the floating HUD and hands quota display over to the menu bar status item.
    /// Untucking restores the HUD at its last anchor position.
    func setTucked(_ tucked: Bool) {
        guard isTuckedInMenuBar != tucked else { return }
        isTuckedInMenuBar = tucked
        UserDefaults.standard.set(tucked, forKey: Self.tuckedKey)
        if tucked {
            collapseWorkItem?.cancel()
            isPinned = false
            isExpanded = false
            panel?.orderOut(nil)
        } else {
            reposition(animated: false)
            panel?.orderFrontRegardless()
        }
    }

    /// Restores the HUD from the menu bar straight into the expanded state.
    func untuckAndExpand() {
        if isTuckedInMenuBar {
            setTucked(false)
        }
        isPinned = true
        expand()
    }

    func togglePinned() {
        isPinned.toggle()
        if isPinned {
            collapseWorkItem?.cancel()
            expand()
        }
    }

    func resetPosition() {
        customAnchorTopCenter = nil
        UserDefaults.standard.removeObject(forKey: Self.anchorXKey)
        UserDefaults.standard.removeObject(forKey: Self.anchorYKey)
        reposition(animated: true)
    }

    func handleHover(_ hovering: Bool) {
        collapseWorkItem?.cancel()
        if hovering {
            expand()
        } else if !isPinned {
            let item = DispatchWorkItem { [weak self] in
                guard let self, !self.isPinned else { return }
                self.collapse()
            }
            collapseWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: item)
        }
    }

    func toggleExpanded() {
        collapseWorkItem?.cancel()
        if isTuckedInMenuBar {
            untuckAndExpand()
            return
        }
        if isExpanded {
            isPinned = false
            collapse()
        } else {
            expand()
        }
    }

    func expand() {
        if isTuckedInMenuBar {
            setTucked(false)
        }
        panel?.orderFrontRegardless()
        guard !isExpanded else { return }
        applyFrame(frameFor(size: expandedSize), animated: false)
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            isExpanded = true
        }
        panel?.invalidateShadow()
    }

    func collapse() {
        guard isExpanded else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
            isExpanded = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
            guard let self, !self.isExpanded else { return }
            self.applyFrame(self.frameFor(size: self.collapsedSize), animated: false)
            self.panel?.invalidateShadow()
        }
    }

    /// Called by NotchView with the measured intrinsic height of the expanded card so
    /// every available subscription row is always visible without clipping.
    func updateExpandedHeight(_ height: CGFloat) {
        guard height > 0 else { return }
        let clamped = min(max(height, 220), 760)
        guard abs(clamped - measuredExpandedHeight) > 0.5 else { return }
        measuredExpandedHeight = clamped
        guard isExpanded else { return }
        applyFrame(frameFor(size: expandedSize), animated: false)
        panel?.invalidateShadow()
    }

    private func reposition(animated: Bool) {
        let size = isExpanded ? expandedSize : collapsedSize
        applyFrame(frameFor(size: size), animated: animated)
        panel?.invalidateShadow()
    }

    private func applyFrame(_ frame: NSRect, animated: Bool) {
        guard let panel else { return }
        isProgrammaticMove = true
        panel.setFrame(frame, display: true, animate: animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.isProgrammaticMove = false
        }
    }

    private func handleUserWindowMove() {
        guard !isProgrammaticMove, let panel else { return }
        let f = panel.frame
        let anchor = CGPoint(x: f.midX, y: f.maxY)
        customAnchorTopCenter = anchor
        UserDefaults.standard.set(Double(anchor.x), forKey: Self.anchorXKey)
        UserDefaults.standard.set(Double(anchor.y), forKey: Self.anchorYKey)
    }

    private func loadSavedAnchor() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.anchorXKey) != nil,
           defaults.object(forKey: Self.anchorYKey) != nil {
            let x = defaults.double(forKey: Self.anchorXKey)
            let y = defaults.double(forKey: Self.anchorYKey)
            customAnchorTopCenter = CGPoint(x: x, y: y)
        }
    }

    /// Computes a clean frame that respects any MacBook display geometry (pill cutout,
    /// classic notch, or non-notch/external monitor) by docking safely below visibleFrame.maxY
    /// unless the user dragged the HUD to a custom screen location.
    private func frameFor(size: NSSize) -> NSRect {
        let targetScreen = screenForAnchor(customAnchorTopCenter) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 875)
        let margin: CGFloat = 8

        let anchorX: CGFloat
        let anchorTopY: CGFloat
        if let custom = customAnchorTopCenter {
            anchorX = custom.x
            anchorTopY = custom.y
        } else {
            anchorX = visible.midX
            anchorTopY = visible.maxY - margin
        }

        // Clamp within the screen's visible bounds so expanding near an edge never clips off-screen.
        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - size.width - margin)
        let x = min(max(anchorX - size.width / 2.0, minX), maxX)

        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - size.height - margin)
        let y = min(max(anchorTopY - size.height, minY), maxY)

        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    private func screenForAnchor(_ point: CGPoint?) -> NSScreen? {
        guard let point else { return nil }
        return NSScreen.screens.first(where: { $0.frame.contains(point) })
    }
}
