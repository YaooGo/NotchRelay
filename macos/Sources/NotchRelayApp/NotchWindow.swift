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
        // Sit just above the menu bar so the Dynamic Island trigger aligns with the hardware pill.
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isMovable = false
        self.isMovableByWindowBackground = false
        self.ignoresMouseEvents = false
    }
}

@MainActor
final class NotchWindowController: ObservableObject {
    @Published var layoutMode: HUDLayoutMode = .dynamicIsland
    @Published var isExpanded = false
    @Published var dropletProgress: CGFloat = 0
    @Published var isPinned = false
    @Published var isHoveringPill = false
    @Published var isHoveringWorkspace = false
    @Published var hoveredTileID: String? = nil
    @Published var selectedAgent: AgentKind? = nil
    @Published var showHorizontalHandoff = true
    @Published private(set) var cutout: DisplayCutoutGeometry = .defaultVirtual
    @Published private(set) var dockOnRightSide = false
    @Published private(set) var isTuckedInMenuBar = false

    private static let layoutModeKey = "notchrelay.layoutMode"
    private static let horizAnchorXKey = "notchrelay.horizAnchorX"
    private static let horizAnchorYKey = "notchrelay.horizAnchorY"
    private static let vertAnchorXKey = "notchrelay.vertAnchorX"
    private static let vertAnchorYKey = "notchrelay.vertAnchorY"
    private static let tuckedKey = "notchrelay.tuckedInMenuBar"

    private var panel: NotchPanel?
    private var collapseWorkItem: DispatchWorkItem?
    private var shrinkWorkItem: DispatchWorkItem?
    private var screenObserver: Any?
    private var moveObserver: Any?
    private var isProgrammaticMove = false

    private var horizAnchorTopCenter: CGPoint?
    private var vertAnchorEdgeTop: CGPoint?
    private var measuredSize: NSSize = NSSize(width: 472, height: 224)

    let shadowPadding: CGFloat = 22
    let verticalDockWidth: CGFloat = 132
    let verticalInspectorWidth: CGFloat = 356
    let verticalGap: CGFloat = 12

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.layoutModeKey),
           let saved = HUDLayoutMode(rawValue: raw) {
            layoutMode = saved
        }
        isTuckedInMenuBar = UserDefaults.standard.bool(forKey: Self.tuckedKey)
        loadSavedAnchors()
        refreshCutoutGeometry()
    }

    func attach(bridge: CoreBridge) {
        refreshCutoutGeometry()
        let initialFrame = computeFrame()
        let panel = NotchPanel(contentRect: initialFrame)
        configureMovability(for: panel)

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
                self?.refreshCutoutGeometry()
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

        // In Dynamic Island mode, give a brief celebratory droplet preview on first launch
        // so the user immediately sees it working, then auto-tuck unless hovered/pinned.
        if layoutMode == .dynamicIsland && !isTuckedInMenuBar {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, self.layoutMode == .dynamicIsland, !self.isTuckedInMenuBar else { return }
                self.expand()
                self.scheduleAutoCollapse(after: 3.6)
            }
        }
    }

    // MARK: - Layout Mode Switching

    func setLayoutMode(_ mode: HUDLayoutMode) {
        guard layoutMode != mode else { return }
        collapseWorkItem?.cancel()
        shrinkWorkItem?.cancel()

        layoutMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.layoutModeKey)

        if isTuckedInMenuBar {
            setTucked(false)
        }

        switch mode {
        case .dynamicIsland:
            selectedAgent = nil
            isPinned = false
            isExpanded = false
            dropletProgress = 0
            refreshCutoutGeometry()
            if let panel { configureMovability(for: panel) }
            reposition(animated: false)
            // Drip open so user immediately sees the new mode.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.expand()
            }

        case .horizontal:
            selectedAgent = nil
            isExpanded = true
            dropletProgress = 1
            if let panel { configureMovability(for: panel) }
            reposition(animated: true)

        case .vertical:
            isExpanded = false
            dropletProgress = 1
            if let panel { configureMovability(for: panel) }
            updateDockSideFromAnchor()
            reposition(animated: true)
        }
    }

    func toggleVerticalAgent(_ agent: AgentKind) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
            if selectedAgent == agent {
                selectedAgent = nil
            } else {
                selectedAgent = agent
            }
        }
        reposition(animated: false)
    }

    func closeVerticalInspector() {
        guard selectedAgent != nil else { return }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            selectedAgent = nil
        }
        reposition(animated: false)
    }

    // MARK: - Visibility & Menu Bar Tuck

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

    func setTucked(_ tucked: Bool) {
        guard isTuckedInMenuBar != tucked else { return }
        isTuckedInMenuBar = tucked
        UserDefaults.standard.set(tucked, forKey: Self.tuckedKey)
        if tucked {
            collapseWorkItem?.cancel()
            shrinkWorkItem?.cancel()
            isPinned = false
            isExpanded = false
            dropletProgress = 0
            selectedAgent = nil
            panel?.orderOut(nil)
        } else {
            refreshCutoutGeometry()
            reposition(animated: false)
            panel?.orderFrontRegardless()
        }
    }

    func untuckAndExpand() {
        if isTuckedInMenuBar {
            setTucked(false)
        }
        if layoutMode == .dynamicIsland {
            isPinned = true
            expand()
        } else {
            reposition(animated: false)
            panel?.orderFrontRegardless()
        }
    }

    func togglePinned() {
        isPinned.toggle()
        if isPinned {
            collapseWorkItem?.cancel()
            if layoutMode == .dynamicIsland {
                expand()
            }
        }
    }

    func resetPosition() {
        horizAnchorTopCenter = nil
        vertAnchorEdgeTop = nil
        UserDefaults.standard.removeObject(forKey: Self.horizAnchorXKey)
        UserDefaults.standard.removeObject(forKey: Self.horizAnchorYKey)
        UserDefaults.standard.removeObject(forKey: Self.vertAnchorXKey)
        UserDefaults.standard.removeObject(forKey: Self.vertAnchorYKey)
        dockOnRightSide = false
        refreshCutoutGeometry()
        reposition(animated: true)
    }

    // MARK: - Dynamic Island Hover & Droplet Expand / Collapse

    func handleHover(_ hovering: Bool) {
        isHoveringPill = hovering
        guard layoutMode == .dynamicIsland else { return }
        collapseWorkItem?.cancel()
        if hovering {
            expand()
        } else if !isPinned {
            scheduleAutoCollapse(after: 0.34)
        }
    }

    func toggleExpanded() {
        collapseWorkItem?.cancel()
        if isTuckedInMenuBar {
            untuckAndExpand()
            return
        }
        guard layoutMode == .dynamicIsland else { return }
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
        shrinkWorkItem?.cancel()
        panel?.orderFrontRegardless()
        guard layoutMode == .dynamicIsland else { return }
        guard !isExpanded else { return }

        refreshCutoutGeometry()
        // Expand window frame first so the metaball Canvas has full vertical space to animate smoothly.
        applyFrame(computeDynamicIslandFrame(expanded: true), animated: false)
        isExpanded = true
        withAnimation(.spring(response: 0.56, dampingFraction: 0.74, blendDuration: 0.08)) {
            dropletProgress = 1.0
        }
    }

    func collapse() {
        guard layoutMode == .dynamicIsland, isExpanded else { return }
        collapseWorkItem?.cancel()
        isExpanded = false
        withAnimation(.spring(response: 0.40, dampingFraction: 0.86, blendDuration: 0.06)) {
            dropletProgress = 0.0
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.layoutMode == .dynamicIsland, !self.isExpanded else { return }
            self.applyFrame(self.computeDynamicIslandFrame(expanded: false), animated: false)
        }
        shrinkWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.44, execute: work)
    }

    private func scheduleAutoCollapse(after seconds: Double) {
        collapseWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isPinned, !self.isHoveringPill else { return }
            self.collapse()
        }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    // MARK: - Dynamic Content Sizing

    func updateMeasuredSize(_ size: NSSize) {
        guard size.width > 40, size.height > 40 else { return }
        let clamped = NSSize(
            width: min(max(size.width, 110), 660),
            height: min(max(size.height, 90), 680)
        )
        guard abs(clamped.width - measuredSize.width) > 1.0 || abs(clamped.height - measuredSize.height) > 1.0 else {
            return
        }
        measuredSize = clamped
        switch layoutMode {
        case .dynamicIsland:
            guard isExpanded else { return }
            applyFrame(computeDynamicIslandFrame(expanded: true), animated: false)
        case .horizontal, .vertical:
            applyFrame(computeFrame(), animated: false)
        }
    }

    // MARK: - Screen & Cutout Detection

    private func primaryTargetScreen() -> NSScreen {
        if layoutMode == .horizontal, let pt = horizAnchorTopCenter, let s = screenContaining(pt) {
            return s
        }
        if layoutMode == .vertical, let pt = vertAnchorEdgeTop, let s = screenContaining(pt) {
            return s
        }
        // Prefer the built-in display with a Dynamic Island / notch if present, else main screen.
        if layoutMode == .dynamicIsland,
           let notchScreen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notchScreen
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    func refreshCutoutGeometry() {
        let screen = primaryTargetScreen()
        cutout = Self.detectCutout(for: screen)
    }

    static func detectCutout(for screen: NSScreen) -> DisplayCutoutGeometry {
        let topInset = screen.safeAreaInsets.top
        guard topInset > 0 else {
            return .defaultVirtual
        }
        if let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let gap = max(0, right.minX - left.maxX)
            if gap >= 36 && gap <= 145 {
                // New MacBook Pro floating pill Dynamic Island (e.g. 59pt gap inside 40pt top safe area).
                let pillH = min(max(topInset - 14.0, 22.0), 28.0)
                let topOffset = max(4.0, (topInset - pillH) / 2.0)
                return DisplayCutoutGeometry(
                    kind: .floatingPill,
                    pillWidth: gap,
                    pillHeight: pillH,
                    pillTopInset: topOffset,
                    topBandHeight: topInset
                )
            } else if gap > 145 {
                // Classic top-attached MacBook Pro notch.
                return DisplayCutoutGeometry(
                    kind: .classicNotch,
                    pillWidth: gap,
                    pillHeight: max(26, topInset - 4),
                    pillTopInset: 0,
                    topBandHeight: topInset
                )
            }
        }
        return .defaultVirtual
    }

    // MARK: - Frame Calculation

    private func reposition(animated: Bool) {
        applyFrame(computeFrame(), animated: animated)
    }

    private func computeFrame() -> NSRect {
        switch layoutMode {
        case .dynamicIsland:
            return computeDynamicIslandFrame(expanded: isExpanded)
        case .horizontal:
            return computeHorizontalFrame()
        case .vertical:
            return computeVerticalFrame()
        }
    }

    private func computeDynamicIslandFrame(expanded: Bool) -> NSRect {
        let screen = primaryTargetScreen()
        let topY = screen.frame.maxY
        let centerX = screen.frame.midX

        if !expanded {
            let w = max(cutout.pillWidth + 36, 108)
            let h = cutout.topBandHeight + 14
            return NSRect(
                x: round(centerX - w / 2.0),
                y: round(topY - h),
                width: round(w),
                height: round(h)
            )
        }

        let cardW = max(measuredSize.width, 430)
        let totalW = min(cardW + shadowPadding * 2, screen.visibleFrame.width - 24)
        let cardH = max(measuredSize.height, 178)
        let totalH = min(cutout.expandedCardTopY + cardH + shadowPadding + 10, screen.frame.height - 60)
        return NSRect(
            x: round(centerX - totalW / 2.0),
            y: round(topY - totalH),
            width: round(totalW),
            height: round(totalH)
        )
    }

    private func computeHorizontalFrame() -> NSRect {
        let screen = primaryTargetScreen()
        let visible = screen.visibleFrame
        let margin: CGFloat = 10

        let w = min(max(measuredSize.width, 360) + shadowPadding * 2, visible.width - margin * 2)
        let h = min(max(measuredSize.height, 140) + shadowPadding * 2, visible.height - margin * 2)

        let anchorX = horizAnchorTopCenter?.x ?? visible.midX
        let anchorTopY = horizAnchorTopCenter?.y ?? (visible.maxY - margin)

        let minX = visible.minX + margin
        let maxX = max(minX, visible.maxX - w - margin)
        let x = min(max(anchorX - w / 2.0, minX), maxX)

        let minY = visible.minY + margin
        let maxY = max(minY, visible.maxY - h - margin)
        let y = min(max(anchorTopY - h, minY), maxY)

        return NSRect(x: round(x), y: round(y), width: round(w), height: round(h))
    }

    private func computeVerticalFrame() -> NSRect {
        let screen = primaryTargetScreen()
        let visible = screen.visibleFrame
        let margin: CGFloat = 12

        let hasInspector = selectedAgent != nil
        let contentW = hasInspector
            ? (verticalDockWidth + verticalGap + verticalInspectorWidth)
            : verticalDockWidth
        let w = min(contentW + shadowPadding * 2, visible.width - margin * 2)
        let contentH = hasInspector ? max(measuredSize.height, 308) : max(measuredSize.height, 176)
        let h = min(contentH + shadowPadding * 2, visible.height - margin * 2)

        let anchor = vertAnchorEdgeTop ?? CGPoint(
            x: visible.minX + margin + shadowPadding,
            y: visible.midY + h / 2.0
        )

        let rawX: CGFloat = dockOnRightSide
            ? (anchor.x - w + shadowPadding)
            : (anchor.x - shadowPadding)

        let minX = visible.minX + 4
        let maxX = max(minX, visible.maxX - w - 4)
        let x = min(max(rawX, minX), maxX)

        let minY = visible.minY + 4
        let maxY = max(minY, visible.maxY - h - 4)
        let y = min(max(anchor.y - h, minY), maxY)

        return NSRect(x: round(x), y: round(y), width: round(w), height: round(h))
    }

    private func configureMovability(for panel: NotchPanel) {
        let movable = (layoutMode != .dynamicIsland)
        panel.isMovable = movable
        panel.isMovableByWindowBackground = movable
    }

    private func applyFrame(_ frame: NSRect, animated: Bool) {
        guard let panel else { return }
        isProgrammaticMove = true
        panel.setFrame(frame, display: true, animate: animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            self?.isProgrammaticMove = false
        }
    }

    private func handleUserWindowMove() {
        guard !isProgrammaticMove, let panel else { return }
        let f = panel.frame
        switch layoutMode {
        case .dynamicIsland:
            break
        case .horizontal:
            let anchor = CGPoint(x: f.midX, y: f.maxY)
            horizAnchorTopCenter = anchor
            UserDefaults.standard.set(Double(anchor.x), forKey: Self.horizAnchorXKey)
            UserDefaults.standard.set(Double(anchor.y), forKey: Self.horizAnchorYKey)
        case .vertical:
            let screen = screenContaining(CGPoint(x: f.midX, y: f.midY)) ?? primaryTargetScreen()
            let onRight = f.midX > screen.visibleFrame.midX
            dockOnRightSide = onRight
            let edgeX = onRight ? (f.maxX - shadowPadding) : (f.minX + shadowPadding)
            let anchor = CGPoint(x: edgeX, y: f.maxY)
            vertAnchorEdgeTop = anchor
            UserDefaults.standard.set(Double(anchor.x), forKey: Self.vertAnchorXKey)
            UserDefaults.standard.set(Double(anchor.y), forKey: Self.vertAnchorYKey)
        }
    }

    private func updateDockSideFromAnchor() {
        let screen = primaryTargetScreen()
        if let anchor = vertAnchorEdgeTop {
            dockOnRightSide = anchor.x > screen.visibleFrame.midX
        } else {
            dockOnRightSide = false
        }
    }

    private func loadSavedAnchors() {
        let d = UserDefaults.standard
        if d.object(forKey: Self.horizAnchorXKey) != nil,
           d.object(forKey: Self.horizAnchorYKey) != nil {
            horizAnchorTopCenter = CGPoint(
                x: d.double(forKey: Self.horizAnchorXKey),
                y: d.double(forKey: Self.horizAnchorYKey)
            )
        }
        if d.object(forKey: Self.vertAnchorXKey) != nil,
           d.object(forKey: Self.vertAnchorYKey) != nil {
            vertAnchorEdgeTop = CGPoint(
                x: d.double(forKey: Self.vertAnchorXKey),
                y: d.double(forKey: Self.vertAnchorYKey)
            )
        }
        updateDockSideFromAnchor()
    }

    private func screenContaining(_ point: CGPoint) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })
    }
}
