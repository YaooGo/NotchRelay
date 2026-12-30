import AppKit
import QuartzCore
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
        // Sit just above the menu bar so the Dynamic Island aligns seamlessly with the hardware pill.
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

/// Hosting view that restricts hit-testing to active HUD regions so a fixed-size transparent
/// Dynamic Island canvas NEVER blocks menu bar icons or underlying apps while animating at 120Hz.
final class InteractiveRegionHostingView<Content: View>: NSHostingView<Content> {
    var shouldAcceptHit: ((NSPoint, NSSize) -> Bool)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let shouldAcceptHit {
            let local = convert(point, from: superview)
            guard shouldAcceptHit(local, bounds.size) else {
                return nil
            }
        }
        return super.hitTest(point)
    }
}

enum DropletTransition: Equatable {
    case none
    case droppingToHorizontal
    case pullingToIsland
}

@MainActor
final class NotchWindowController: ObservableObject {
    @Published var layoutMode: HUDLayoutMode = .dynamicIsland
    @Published var dropletTransition: DropletTransition = .none
    @Published var isExpanded = false
    @Published var isAnimatingDroplet = false
    @Published var isPinned = false
    @Published var isHoveringPill = false
    @Published var isHoveringWorkspace = false
    @Published var hoveredTileID: String? = nil
    @Published var selectedAgent: AgentKind? = nil
    @Published var showHorizontalHandoff = true
    @Published private(set) var cutout: DisplayCutoutGeometry = .defaultVirtual
    @Published private(set) var dockOnRightSide = false
    @Published private(set) var isTuckedInMenuBar = false
    @Published private(set) var measuredCardSize: CGSize = CGSize(width: 472, height: 214)

    // Real-time 120fps TimelineView droplet animation clock (zero NSWindow.setFrame jitter).
    private var animStartTime: TimeInterval = 0
    private var animDuration: TimeInterval = 0.64
    private var animFromProgress: CGFloat = 0
    private var animToProgress: CGFloat = 0
    private var animEndWorkItem: DispatchWorkItem?

    private static let islandWindowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
    private static let layoutModeKey = "notchrelay.layoutMode"
    private static let horizAnchorXKey = "notchrelay.horizAnchorX"
    private static let horizAnchorYKey = "notchrelay.horizAnchorY"
    private static let vertAnchorXKey = "notchrelay.vertAnchorX"
    private static let vertAnchorYKey = "notchrelay.vertAnchorY"
    private static let tuckedKey = "notchrelay.tuckedInMenuBar"

    private var panel: NotchPanel?
    private var screenObserver: Any?
    private var moveObserver: Any?
    private var globalClickMonitor: Any?
    private var isProgrammaticMove = false

    private var horizAnchorTopCenter: CGPoint?
    private var vertAnchorEdgeTop: CGPoint?

    let shadowPadding: CGFloat = 28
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

    /// True when the system's native macOS 27.3 Dynamic Island (`ActivityKit`) owns the
    /// Dynamic Island presentation, so our custom NSPanel overlay stays hidden to avoid overlap.
    var usesNativeDynamicIsland: Bool {
        layoutMode == .dynamicIsland && NativeDynamicIslandBridge.shared.isSupported
    }

    func attach(bridge: CoreBridge) {
        refreshCutoutGeometry()
        let initialFrame = computeFrame()
        let panel = NotchPanel(contentRect: initialFrame)
        configureMovability(for: panel)

        let rootView = NotchView(controller: self, bridge: bridge)
        let hostingView = InteractiveRegionHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.isOpaque = false
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.shouldAcceptHit = { [weak self] localPoint, viewSize in
            guard let self else { return true }
            return self.isPointInsideActiveHUD(localPoint: localPoint, viewSize: viewSize)
        }

        panel.contentView = hostingView
        if isTuckedInMenuBar || usesNativeDynamicIsland {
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
    }

    // MARK: - 120Hz Real-Time Droplet Progress Clock

    /// Evaluates the exact liquid droplet animation progress `[0, 1]` at `date`.
    /// Called every frame by `TimelineView(.animation)` while `isAnimatingDroplet == true`.
    func currentDropletProgress(at date: Date) -> CGFloat {
        guard isAnimatingDroplet else {
            return animToProgress
        }
        let elapsed = date.timeIntervalSinceReferenceDate - animStartTime
        let rawT = min(max(elapsed / max(animDuration, 0.01), 0), 1)
        let eased: Double
        if animToProgress > animFromProgress {
            // Opening: Apple-native spring-like quintic ease-out (immediate glide, velvety settle)
            eased = 1.0 - pow(1.0 - rawT, 3.6)
        } else {
            // Closing: crisp, fluid ease-in-out suction straight back into the Dynamic Island
            eased = rawT < 0.5
                ? 4.0 * rawT * rawT * rawT
                : 1.0 - pow(-2.0 * rawT + 2.0, 3.0) / 2.0
        }
        return animFromProgress + (animToProgress - animFromProgress) * CGFloat(eased)
    }

    private func startDropletAnimation(
        to target: CGFloat,
        duration: TimeInterval,
        from explicitStart: CGFloat? = nil,
        warmUpDelay: TimeInterval = 0.016,
        onComplete: (() -> Void)? = nil
    ) {
        let now = Date()
        let current = explicitStart ?? currentDropletProgress(at: now)
        animEndWorkItem?.cancel()

        animFromProgress = current
        animToProgress = target
        // 1-frame warm-up lets NSPanel commit its first frame cleanly at the exact start progress
        // before motion begins, avoiding a skipped opening frame.
        animStartTime = now.timeIntervalSinceReferenceDate + warmUpDelay
        animDuration = duration
        isAnimatingDroplet = true

        let finish = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isAnimatingDroplet = false
            onComplete?()
        }
        animEndWorkItem = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + warmUpDelay + duration + 0.02, execute: finish)
    }

    /// Exact visual top Y (inside the Dynamic Island canvas) where the Horizontal Glass Bar sits,
    /// computed directly from `screen.visibleFrame.maxY` so the handoff from the 120Hz liquid
    /// droplet canvas to the floating Horizontal panel is 0.0-pixel exact on every display.
    var dropletCardEndTopY: CGFloat {
        if dropletTransition != .none {
            let screen = primaryTargetScreen()
            let menuBarBand = screen.frame.maxY - screen.visibleFrame.maxY
            return (menuBarBand > 0 ? menuBarBand : cutout.topBandHeight) + 10 + shadowPadding
        }
        return cutout.expandedCardTopY
    }

    // MARK: - Hit-Testing for Fixed-Size Transparent Canvas

    /// Returns true only when `localPoint` (bottom-left AppKit coords) falls inside the visible
    /// Dynamic Island pill or expanded Liquid Glass card. All surrounding transparent pixels
    /// pass clicks straight through to the menu bar and underlying apps.
    func isPointInsideActiveHUD(localPoint: NSPoint, viewSize: NSSize) -> Bool {
        if dropletTransition != .none { return false }
        guard layoutMode == .dynamicIsland else { return true }
        let topY = viewSize.height - localPoint.y
        let midX = viewSize.width / 2.0

        // 1. Compact black Dynamic Island pill at top center
        let pillHalfW = cutout.compactPillWidth / 2.0 + 6.0
        let inPill = abs(localPoint.x - midX) <= pillHalfW
            && topY >= max(0, cutout.pillTopInset - 4.0)
            && topY <= cutout.pillBottomY + 6.0
        if inPill { return true }

        // 2. Expanded Liquid Glass card below the pill
        if isExpanded {
            let cardHalfW = max(measuredCardSize.width, 452) / 2.0 + 4.0
            let cardTop = cutout.expandedCardTopY - 4.0
            let cardBottom = cutout.expandedCardTopY + max(measuredCardSize.height, 190) + 4.0
            let inCard = abs(localPoint.x - midX) <= cardHalfW
                && topY >= cardTop
                && topY <= cardBottom
            if inCard { return true }
        }

        return false
    }

    // MARK: - Layout Mode Switching

    func setLayoutMode(_ mode: HUDLayoutMode) {
        guard layoutMode != mode else { return }
        let previousMode = layoutMode
        animEndWorkItem?.cancel()
        removeOutsideClickMonitor()

        layoutMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.layoutModeKey)

        if isTuckedInMenuBar {
            setTucked(false)
        }

        let nativeIslandAvailable = NativeDynamicIslandBridge.shared.isSupported

        switch mode {
        case .dynamicIsland:
            selectedAgent = nil
            isPinned = false
            isExpanded = false
            isHoveringPill = false
            refreshCutoutGeometry()

            if previousMode == .horizontal && nativeIslandAvailable {
                // Silky 120Hz liquid droplet pull-back from Horizontal Glass Bar up into Native Dynamic Island.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                dropletTransition = .pullingToIsland
                if let panel {
                    configureMovability(for: panel)
                    applyFrame(computeDynamicIslandCanvasFrame(), animated: false)
                    panel.orderFrontRegardless()
                }
                CATransaction.commit()
                startDropletAnimation(to: 0.0, duration: 0.32, from: 1.0) { [weak self] in
                    guard let self, self.layoutMode == .dynamicIsland else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.dropletTransition = .none
                    self.panel?.orderOut(nil)
                    CATransaction.commit()
                }
            } else {
                dropletTransition = .none
                isAnimatingDroplet = false
                animFromProgress = 0
                animToProgress = 0
                if let panel { configureMovability(for: panel) }
                if usesNativeDynamicIsland {
                    panel?.orderOut(nil)
                } else {
                    reposition(animated: false)
                    panel?.orderFrontRegardless()
                }
            }

        case .horizontal:
            selectedAgent = nil
            isExpanded = true
            isHoveringPill = false
            refreshCutoutGeometry()

            if previousMode == .dynamicIsland && nativeIslandAvailable {
                // Drop straight out of the hardware Dynamic Island via 120Hz metaball liquid droplet.
                horizAnchorTopCenter = nil
                UserDefaults.standard.removeObject(forKey: Self.horizAnchorXKey)
                UserDefaults.standard.removeObject(forKey: Self.horizAnchorYKey)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                dropletTransition = .droppingToHorizontal
                if let panel {
                    configureMovability(for: panel)
                    applyFrame(computeDynamicIslandCanvasFrame(), animated: false)
                    panel.orderFrontRegardless()
                }
                CATransaction.commit()
                startDropletAnimation(to: 1.0, duration: 0.40, from: 0.0) { [weak self] in
                    guard let self, self.layoutMode == .horizontal else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.dropletTransition = .none
                    if let panel = self.panel {
                        self.configureMovability(for: panel)
                        self.applyFrame(self.computeHorizontalFrame(), animated: false)
                        panel.orderFrontRegardless()
                    }
                    CATransaction.commit()
                }
            } else {
                dropletTransition = .none
                isAnimatingDroplet = false
                animFromProgress = 1
                animToProgress = 1
                if let panel { configureMovability(for: panel) }
                reposition(animated: true)
                panel?.orderFrontRegardless()
            }

        case .vertical:
            dropletTransition = .none
            isExpanded = false
            isAnimatingDroplet = false
            isHoveringPill = false
            if let panel { configureMovability(for: panel) }
            updateDockSideFromAnchor()
            reposition(animated: true)
            panel?.orderFrontRegardless()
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
            if !usesNativeDynamicIsland {
                panel?.orderFrontRegardless()
            }
        } else {
            removeOutsideClickMonitor()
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
            animEndWorkItem?.cancel()
            removeOutsideClickMonitor()
            isPinned = false
            isExpanded = false
            isAnimatingDroplet = false
            animFromProgress = 0
            animToProgress = 0
            isHoveringPill = false
            selectedAgent = nil
            panel?.orderOut(nil)
        } else {
            refreshCutoutGeometry()
            if usesNativeDynamicIsland {
                panel?.orderOut(nil)
            } else {
                reposition(animated: false)
                panel?.orderFrontRegardless()
            }
        }
    }

    func untuckAndExpand() {
        if isTuckedInMenuBar {
            setTucked(false)
        }
        if layoutMode == .dynamicIsland {
            if usesNativeDynamicIsland {
                setLayoutMode(.horizontal)
            } else {
                expand()
            }
        } else {
            reposition(animated: false)
            panel?.orderFrontRegardless()
        }
    }

    func togglePinned() {
        isPinned.toggle()
        if isPinned {
            removeOutsideClickMonitor()
            if layoutMode == .dynamicIsland && !isExpanded {
                expand()
            }
        } else if layoutMode == .dynamicIsland && isExpanded {
            installOutsideClickMonitor()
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

    // MARK: - Dynamic Island Click-to-Toggle (Zero Window Resize, Pure 120Hz Liquid Droplet)

    func toggleExpanded() {
        if isTuckedInMenuBar {
            untuckAndExpand()
            return
        }
        guard layoutMode == .dynamicIsland, !usesNativeDynamicIsland else { return }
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
        guard layoutMode == .dynamicIsland, !usesNativeDynamicIsland else { return }
        guard !isExpanded else { return }

        // Notice: ZERO panel.setFrame call here! The transparent canvas is already sized for
        // full droplet + card animation, so Metal renders all 120fps frames with zero hitch.
        isExpanded = true
        startDropletAnimation(to: 1.0, duration: 0.64)
        if !isPinned {
            installOutsideClickMonitor()
        }
    }

    func collapse() {
        guard layoutMode == .dynamicIsland, isExpanded else { return }
        removeOutsideClickMonitor()
        selectedAgent = nil
        isHoveringPill = false

        isExpanded = false
        startDropletAnimation(to: 0.0, duration: 0.48)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      self.layoutMode == .dynamicIsland,
                      self.isExpanded,
                      !self.isPinned,
                      let panel = self.panel else { return }
                let screenPt = NSEvent.mouseLocation
                let localPt = NSPoint(x: screenPt.x - panel.frame.minX, y: screenPt.y - panel.frame.minY)
                if !self.isPointInsideActiveHUD(localPoint: localPt, viewSize: panel.frame.size) {
                    self.collapse()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    // MARK: - Dynamic Content Sizing

    func updateMeasuredSize(_ size: CGSize) {
        guard size.width > 40, size.height > 40 else { return }
        let clamped = CGSize(
            width: min(max(size.width, 110), 660),
            height: min(max(size.height, 90), 680)
        )
        guard abs(clamped.width - measuredCardSize.width) > 1.0 || abs(clamped.height - measuredCardSize.height) > 1.0 else {
            return
        }
        measuredCardSize = clamped
        guard dropletTransition == .none && !isAnimatingDroplet else { return }
        switch layoutMode {
        case .dynamicIsland:
            if let panel {
                let needed = computeDynamicIslandCanvasFrame()
                if abs(panel.frame.width - needed.width) > 4 || abs(panel.frame.height - needed.height) > 4 {
                    applyFrame(needed, animated: false)
                }
            }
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

    /// Computes pixel-accurate Dynamic Island / Notch geometry from `NSScreen` safe area metrics.
    static func detectCutout(for screen: NSScreen) -> DisplayCutoutGeometry {
        let topInset = screen.safeAreaInsets.top
        guard topInset > 0 else {
            return .defaultVirtual
        }
        if let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let gap = max(0, right.minX - left.maxX)
            if gap >= 36 && gap <= 145 {
                // New MacBook Pro floating pill Dynamic Island (~58x31pt @ top 5.5pt inside 40pt top inset).
                let pillH = min(max(topInset - 8.0, 30.0), 34.0)
                let topOffset = max(4.0, round((topInset - pillH) * 0.68 * 2.0) / 2.0)
                return DisplayCutoutGeometry(
                    kind: .floatingPill,
                    pillWidth: gap,
                    pillHeight: pillH,
                    pillTopInset: topOffset,
                    topBandHeight: topInset
                )
            } else if gap > 145 {
                // Classic top-edge-attached MacBook Pro / Air notch: match full `safeAreaInsets.top`
                // height so the side ears flush-align vertically with the physical hardware notch.
                return DisplayCutoutGeometry(
                    kind: .classicNotch,
                    pillWidth: gap,
                    pillHeight: max(28, topInset),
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
            return computeDynamicIslandCanvasFrame()
        case .horizontal:
            return computeHorizontalFrame()
        case .vertical:
            return computeVerticalFrame()
        }
    }

    /// Fixed generous transparent canvas centered on the hardware Dynamic Island pill.
    /// Never changes size during expand/collapse -> guarantees silky 120Hz liquid animation.
    private func computeDynamicIslandCanvasFrame() -> NSRect {
        let screen = primaryTargetScreen()
        let topY = screen.frame.maxY
        let centerX = screen.frame.midX

        let cardW = max(measuredCardSize.width, 472)
        let totalW = min(max(cardW + shadowPadding * 2, 540), screen.visibleFrame.width - 20)
        let cardH = max(measuredCardSize.height, 210)
        let menuBarBand = screen.frame.maxY - screen.visibleFrame.maxY
        let baseTop = max(cutout.expandedCardTopY, (menuBarBand > 0 ? menuBarBand : cutout.topBandHeight) + 10 + shadowPadding)
        let totalH = min(max(baseTop + cardH + shadowPadding + 24, 340), screen.frame.height - 60)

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

        let w = min(max(measuredCardSize.width, 360) + shadowPadding * 2, visible.width - margin * 2)
        let h = min(max(measuredCardSize.height, 110) + shadowPadding * 2, visible.height - margin * 2)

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
        let contentH = hasInspector ? max(measuredCardSize.height, 308) : max(measuredCardSize.height, 96)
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
        let usesIslandOverlay = (layoutMode == .dynamicIsland || dropletTransition != .none)
        panel.isMovable = !usesIslandOverlay
        panel.isMovableByWindowBackground = !usesIslandOverlay
        // Only Dynamic Island and its droplet transitions need statusWindow+2 (above the menu bar).
        // Horizontal and Vertical HUD cards use `.floating` so Settings / Connections / Studio windows
        // open on top and can freely be clicked to the front.
        panel.level = usesIslandOverlay ? Self.islandWindowLevel : .floating
    }

    private func applyFrame(_ frame: NSRect, animated: Bool) {
        guard let panel else { return }
        isProgrammaticMove = true
        if !animated {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.setFrame(frame, display: true, animate: false)
            CATransaction.commit()
        } else {
            panel.setFrame(frame, display: true, animate: true)
        }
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
