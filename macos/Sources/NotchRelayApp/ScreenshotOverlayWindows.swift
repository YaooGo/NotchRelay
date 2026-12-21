import AppKit
import Carbon.HIToolbox
import QuartzCore
import SwiftUI

// MARK: - Non-Activating Floating Screenshot Preview Pill

private final class NonActivatingOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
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
final class ScreenshotPreviewWindowController {
    private var panel: NonActivatingOverlayPanel?
    private var autoDismissTask: Task<Void, Never>?
    private var isHovered = false
    private let dismissDelaySeconds: UInt64 = 3_600_000_000 // 3.6s

    func show(
        screenshot: CapturedScreenshot,
        onCopy: @escaping (CapturedScreenshot) -> Void,
        onSave: @escaping (CapturedScreenshot, Bool) -> Bool,
        onPin: @escaping (CapturedScreenshot) -> Void
    ) {
        dismiss(animated: false)

        let cardWidth: CGFloat = 292
        let cardHeight: CGFloat = 92
        let shadowPad: CGFloat = 18
        let totalSize = NSSize(width: cardWidth + shadowPad * 2, height: cardHeight + shadowPad * 2)

        guard let screen = Self.activeScreen() else { return }
        let visible = screen.visibleFrame
        let margin: CGFloat = 16
        let finalFrame = NSRect(
            x: round(visible.maxX - totalSize.width - margin + shadowPad),
            y: round(visible.minY + margin - shadowPad),
            width: totalSize.width,
            height: totalSize.height
        )
        let startFrame = finalFrame.offsetBy(dx: 0, dy: -14)

        let panel = NonActivatingOverlayPanel(contentRect: startFrame)
        panel.alphaValue = 0

        let pillState = ScreenshotPreviewPillState()
        let view = ScreenshotPreviewPillView(
            screenshot: screenshot,
            state: pillState,
            shadowPadding: shadowPad,
            onHoverChange: { [weak self] hovering in
                self?.handleHoverChange(hovering)
            },
            onCopy: {
                onCopy(screenshot)
            },
            onSave: { askLocation in
                onSave(screenshot, askLocation)
            },
            onPin: { [weak self] in
                self?.dismiss(animated: false)
                onPin(screenshot)
            },
            onClose: { [weak self] in
                self?.dismiss(animated: true)
            }
        )

        let hosting = NSHostingView(rootView: view)
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(finalFrame, display: true)
        }

        scheduleAutoDismiss()
    }

    func dismiss(animated: Bool) {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        isHovered = false

        guard let currentPanel = panel else { return }
        panel = nil

        if !animated {
            currentPanel.orderOut(nil)
            currentPanel.close()
            return
        }

        let targetFrame = currentPanel.frame.offsetBy(dx: 0, dy: -10)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            currentPanel.animator().alphaValue = 0
            currentPanel.animator().setFrame(targetFrame, display: true)
        }, completionHandler: {
            Task { @MainActor in
                currentPanel.orderOut(nil)
                currentPanel.close()
            }
        })
    }

    private func handleHoverChange(_ hovering: Bool) {
        isHovered = hovering
        if hovering {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        } else {
            scheduleAutoDismiss(delayNanoseconds: 1_800_000_000)
        }
    }

    private func scheduleAutoDismiss(delayNanoseconds: UInt64? = nil) {
        autoDismissTask?.cancel()
        let delay = delayNanoseconds ?? dismissDelaySeconds
        autoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self, !self.isHovered else { return }
            self.dismiss(animated: true)
        }
    }

    private static func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}

@MainActor
private final class ScreenshotPreviewPillState: ObservableObject {
    @Published var didSave = false
    @Published var didRecopy = false
}

private struct ScreenshotPreviewPillView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var i18n = LanguageManager.shared
    @ObservedObject var state: ScreenshotPreviewPillState

    let screenshot: CapturedScreenshot
    let shadowPadding: CGFloat
    let onHoverChange: (Bool) -> Void
    let onCopy: () -> Void
    let onSave: (Bool) -> Bool
    let onPin: () -> Void
    let onClose: () -> Void

    init(
        screenshot: CapturedScreenshot,
        state: ScreenshotPreviewPillState,
        shadowPadding: CGFloat,
        onHoverChange: @escaping (Bool) -> Void,
        onCopy: @escaping () -> Void,
        onSave: @escaping (Bool) -> Bool,
        onPin: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.screenshot = screenshot
        self.state = state
        self.shadowPadding = shadowPadding
        self.onHoverChange = onHoverChange
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onClose = onClose
    }

    var body: some View {
        HStack(spacing: 11) {
            // Crisp rounded screenshot thumbnail (click to pin on screen)
            Button(action: onPin) {
                Image(nsImage: screenshot.image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 78, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(i18n.t(.screenshotPinHelp))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(red: 0.16, green: 0.80, blue: 0.56))

                    Text(state.didSave ? i18n.t(.screenshotSavedBadge) : i18n.t(.screenshotCopiedBadge))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Text("⌘V")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(ThemePalette.skyBlue)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                }

                Text(screenshot.dimensionsLabel)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))

                HStack(spacing: 5) {
                    pillActionButton(
                        icon: state.didRecopy ? "checkmark" : "doc.on.doc",
                        help: i18n.t(.screenshotCopyHelp),
                        accent: state.didRecopy ? Color(red: 0.16, green: 0.80, blue: 0.56) : nil
                    ) {
                        onCopy()
                        state.didRecopy = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            state.didRecopy = false
                        }
                    }

                    pillActionButton(
                        icon: state.didSave ? "checkmark" : "square.and.arrow.down",
                        help: i18n.t(.screenshotSaveHelp),
                        accent: state.didSave ? Color(red: 0.16, green: 0.80, blue: 0.56) : nil
                    ) {
                        let askLocation = NSEvent.modifierFlags.contains(.option)
                        if onSave(askLocation) {
                            state.didSave = true
                        }
                    }

                    pillActionButton(
                        icon: "pin",
                        help: i18n.t(.screenshotPinHelp),
                        accent: nil,
                        action: onPin
                    )

                    Spacer(minLength: 0)

                    pillActionButton(
                        icon: "xmark",
                        help: i18n.t(.close),
                        accent: nil,
                        action: onClose
                    )
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: 292, height: 92)
        .background {
            LiquidGlassSurface(cornerRadius: 20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(
            color: colorScheme == .dark ? Color.black.opacity(0.36) : ThemePalette.skyBlue.opacity(0.20),
            radius: 16,
            y: 8
        )
        .padding(shadowPadding)
        .onHover { hovering in
            onHoverChange(hovering)
        }
    }

    private func pillActionButton(
        icon: String,
        help: String,
        accent: Color?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(accent ?? ThemePalette.primaryText(colorScheme).opacity(0.84))
                .frame(width: 22, height: 22)
                .background(ThemePalette.chipFill(colorScheme), in: Circle())
                .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Shottr-Style Pinned Floating Screenshot Window

private final class PinnedScreenshotPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    var onEscape: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.isMovable = true
        self.isMovableByWindowBackground = true
        self.isReleasedWhenClosed = false
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor
final class PinnedScreenshotManager {
    private var panels: [UUID: PinnedScreenshotPanel] = [:]

    func pin(
        screenshot: CapturedScreenshot,
        onCopy: @escaping (CapturedScreenshot) -> Void,
        onSave: @escaping (CapturedScreenshot, Bool) -> Void
    ) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first else {
            return
        }
        let visible = screen.visibleFrame

        // Preserve exact image aspect ratio, scaling gently up if tiny or down if huge.
        let rawW = screenshot.image.size.width > 0 ? screenshot.image.size.width : CGFloat(max(screenshot.pixelWidth, 1))
        let rawH = screenshot.image.size.height > 0 ? screenshot.image.size.height : CGFloat(max(screenshot.pixelHeight, 1))
        let maxW = visible.width * 0.72
        let maxH = visible.height * 0.72
        let minSide: CGFloat = 120
        let upScale = max(1.0, minSide / max(min(rawW, rawH), 1))
        let downScale = min(1.0, min(maxW / (rawW * upScale), maxH / (rawH * upScale)))
        let finalScale = upScale * downScale
        let width = max(80, round(rawW * finalScale))
        let height = max(60, round(rawH * finalScale))

        let cascadeOffset = CGFloat(panels.count % 6) * 24.0
        let originX = round(visible.midX - width / 2.0 + cascadeOffset)
        let originY = round(visible.midY - height / 2.0 - cascadeOffset)
        let frame = NSRect(x: originX, y: originY, width: width, height: height)

        let panel = PinnedScreenshotPanel(contentRect: frame)
        panel.contentAspectRatio = NSSize(width: rawW, height: rawH)
        panel.minSize = NSSize(width: 80, height: 60)

        let shotID = screenshot.id
        let closeAction: () -> Void = { [weak self] in
            self?.close(id: shotID)
        }
        panel.onEscape = closeAction

        let pinState = PinnedScreenshotViewState()
        let rootView = PinnedScreenshotContentView(
            screenshot: screenshot,
            state: pinState,
            onCopy: { onCopy(screenshot) },
            onSave: { askLocation in onSave(screenshot, askLocation) },
            onClose: closeAction
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        panels[shotID] = panel
        panel.orderFrontRegardless()
    }

    func close(id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        panel.orderOut(nil)
        panel.close()
    }

    func closeAll() {
        let all = Array(panels.values)
        panels.removeAll()
        for panel in all {
            panel.orderOut(nil)
            panel.close()
        }
    }
}

@MainActor
private final class PinnedScreenshotViewState: ObservableObject {
    @Published var isHovering = false
    @Published var didCopy = false
}

private struct PinnedScreenshotContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var i18n = LanguageManager.shared
    @ObservedObject var state: PinnedScreenshotViewState

    let screenshot: CapturedScreenshot
    let onCopy: () -> Void
    let onSave: (Bool) -> Void
    let onClose: () -> Void

    init(
        screenshot: CapturedScreenshot,
        state: PinnedScreenshotViewState,
        onCopy: @escaping () -> Void,
        onSave: @escaping (Bool) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.screenshot = screenshot
        self.state = state
        self.onCopy = onCopy
        self.onSave = onSave
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: screenshot.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    ThemePalette.skyHighlight.opacity(0.65),
                                    ThemePalette.hotPink.opacity(0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )

            if state.isHovering {
                HStack(spacing: 5) {
                    overlayButton(
                        icon: state.didCopy ? "checkmark" : "doc.on.doc",
                        help: i18n.t(.screenshotCopyHelp)
                    ) {
                        onCopy()
                        state.didCopy = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            state.didCopy = false
                        }
                    }

                    overlayButton(
                        icon: "square.and.arrow.down",
                        help: i18n.t(.screenshotSaveHelp)
                    ) {
                        onSave(NSEvent.modifierFlags.contains(.option))
                    }

                    overlayButton(
                        icon: "xmark",
                        help: i18n.t(.close),
                        action: onClose
                    )
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(ThemePalette.iceWhite.opacity(0.28), lineWidth: 0.6))
                .padding(8)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                state.isHovering = hovering
            }
        }
        .onTapGesture(count: 2) {
            onClose()
        }
        .contextMenu {
            Button(i18n.t(.screenshotCopyAction)) {
                onCopy()
            }
            Button(i18n.t(.screenshotSaveDesktopAction)) {
                onSave(false)
            }
            Button(i18n.t(.screenshotSaveAsAction)) {
                onSave(true)
            }
            Divider()
            Button(i18n.t(.close)) {
                onClose()
            }
        }
    }

    private func overlayButton(
        icon: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
                .frame(width: 22, height: 22)
                .background(ThemePalette.chipFill(colorScheme), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Liquid Glass Screenshot Shortcut Picker & Custom Recorder Window

private final class ShortcutPickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.isReleasedWhenClosed = false
    }
}

@MainActor
private final class ShortcutRecorderState: ObservableObject {
    @Published var isRecording = false
    @Published var validationHint: String? = nil
}

@MainActor
final class ScreenshotShortcutWindowController: NSObject, NSWindowDelegate {
    private var panel: ShortcutPickerPanel?
    private weak var manager: ScreenshotManager?
    private let recorderState = ShortcutRecorderState()
    private var keyMonitor: Any?

    func show(manager: ScreenshotManager) {
        self.manager = manager

        if let existing = panel {
            NSApp.activate(ignoringOtherApps: true)
            existing.center()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let width: CGFloat = 424
        let height: CGFloat = 430
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let panel = ShortcutPickerPanel(contentRect: rect)
        panel.delegate = self

        let rootView = ScreenshotShortcutPickerView(
            manager: manager,
            recorderState: recorderState,
            onToggleRecording: { [weak self] in
                self?.toggleRecording()
            },
            onSelectPreset: { [weak self] preset in
                self?.stopRecording(resumeHotkey: false)
                manager.setShortcut(preset, enableIfDisabled: true)
            },
            onTestCapture: { [weak self] in
                self?.close()
                manager.captureInteractive(delay: 0.18)
            },
            onClose: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.center()

        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        stopRecording(resumeHotkey: true)
        guard let current = panel else { return }
        panel = nil
        current.orderOut(nil)
        current.close()
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording(resumeHotkey: true)
        panel = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        if recorderState.isRecording {
            stopRecording(resumeHotkey: true)
        }
    }

    private func toggleRecording() {
        if recorderState.isRecording {
            stopRecording(resumeHotkey: true)
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard !recorderState.isRecording else { return }
        recorderState.validationHint = nil
        recorderState.isRecording = true
        manager?.suspendHotkeyForRecording()

        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleRecordedKeyEvent(event)
        }
    }

    private func stopRecording(resumeHotkey: Bool) {
        removeKeyMonitor()
        let wasRecording = recorderState.isRecording
        recorderState.isRecording = false
        recorderState.validationHint = nil
        if wasRecording && resumeHotkey {
            manager?.resumeHotkeyAfterRecording()
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handleRecordedKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard recorderState.isRecording else { return event }
        if UInt32(event.keyCode) == UInt32(kVK_Escape) {
            stopRecording(resumeHotkey: true)
            return nil
        }
        guard let captured = ScreenshotShortcut(nsEvent: event) else {
            recorderState.validationHint = LanguageManager.shared.t(.screenshotShortcutInvalidHint)
            return nil
        }
        stopRecording(resumeHotkey: false)
        manager?.setShortcut(captured, enableIfDisabled: true)
        return nil
    }
}

private struct ScreenshotShortcutPickerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var manager: ScreenshotManager
    @ObservedObject var recorderState: ShortcutRecorderState
    @ObservedObject private var i18n = LanguageManager.shared

    let onToggleRecording: () -> Void
    let onSelectPreset: (ScreenshotShortcut) -> Void
    let onTestCapture: () -> Void
    let onClose: () -> Void

    private var statusBadge: (text: String, color: Color) {
        if !manager.isHotkeyEnabled {
            return (i18n.t(.screenshotStatusDisabled), ThemePalette.secondaryText(colorScheme))
        }
        switch manager.hotkeyState {
        case .registered:
            return (i18n.t(.screenshotStatusActive), Color(red: 0.16, green: 0.80, blue: 0.56))
        case .failed:
            return (i18n.t(.screenshotStatusConflict), ThemePalette.hotPink)
        case .disabled:
            return (i18n.t(.screenshotStatusDisabled), ThemePalette.secondaryText(colorScheme))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ThemePalette.skyBlue)
                    .frame(width: 28, height: 28)
                    .background(ThemePalette.skyBlue.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(i18n.t(.screenshotShortcutTitle))
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    Text(i18n.t(.screenshotShortcutSubtitle))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Circle()
                        .fill(statusBadge.color)
                        .frame(width: 6, height: 6)
                    Text(statusBadge.text)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(statusBadge.color)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(statusBadge.color.opacity(0.14), in: Capsule())

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.8))
                        .frame(width: 24, height: 24)
                        .background(ThemePalette.chipFill(colorScheme), in: Circle())
                        .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            // Custom Key-Combo Recorder Box
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Button(action: onToggleRecording) {
                        HStack(spacing: 8) {
                            if recorderState.isRecording {
                                Circle()
                                    .fill(ThemePalette.hotPink)
                                    .frame(width: 7, height: 7)
                                Text(i18n.t(.screenshotPressComboPrompt))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                                    .lineLimit(1)
                            } else {
                                HStack(spacing: 4) {
                                    ForEach(Array(manager.shortcut.keycapTokens.enumerated()), id: \.offset) { _, token in
                                        Text(token)
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                            .foregroundStyle(ThemePalette.primaryText(colorScheme))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
                                            )
                                    }
                                }
                                .opacity(manager.isHotkeyEnabled ? 1.0 : 0.45)

                                Spacer(minLength: 4)

                                Text(i18n.t(.screenshotClickToRecord))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(ThemePalette.skyBlue)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            recorderState.isRecording
                                ? ThemePalette.skyBlue.opacity(0.16)
                                : ThemePalette.chipFill(colorScheme),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    recorderState.isRecording ? ThemePalette.skyBlue : ThemePalette.chipBorder(colorScheme),
                                    lineWidth: recorderState.isRecording ? 1.4 : 0.75
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Toggle("", isOn: $manager.isHotkeyEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .help(i18n.t(.menuScreenshotHotkey))
                }

                if let hint = recorderState.validationHint {
                    Text(hint)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.hotPink)
                } else if case .failed = manager.hotkeyState, manager.isHotkeyEnabled {
                    Text(i18n.t(.screenshotConflictHint))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.hotPink)
                }
            }

            // Quick Presets Grid
            VStack(alignment: .leading, spacing: 7) {
                Text(i18n.t(.screenshotQuickPresets))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                    .tracking(0.8)

                let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 4)
                LazyVGrid(columns: columns, spacing: 7) {
                    ForEach(ScreenshotShortcut.presets, id: \.self) { preset in
                        let isSelected = manager.isHotkeyEnabled && manager.shortcut == preset
                        Button {
                            onSelectPreset(preset)
                        } label: {
                            Text(preset.displayString)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(isSelected ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    isSelected
                                        ? LinearGradient(
                                            colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.85)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                        : LinearGradient(
                                            colors: [ThemePalette.chipFill(colorScheme), ThemePalette.chipFill(colorScheme)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? ThemePalette.skyHighlight.opacity(0.6) : ThemePalette.chipBorder(colorScheme),
                                            lineWidth: 0.7
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()
                .overlay(ThemePalette.divider(colorScheme))

            // Options toggles
            VStack(spacing: 8) {
                optionRow(title: i18n.t(.menuScreenshotSound), isOn: $manager.playSound)
                optionRow(title: i18n.t(.menuScreenshotPreview), isOn: $manager.showFloatingPreview)
                optionRow(title: i18n.t(.menuScreenshotNoShadow), isOn: $manager.omitWindowShadow)
            }

            // Footer Actions
            HStack(spacing: 8) {
                Button {
                    onSelectPreset(.optionA)
                } label: {
                    Text(i18n.t(.screenshotResetDefault))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onTestCapture) {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 11, weight: .bold))
                        Text(i18n.t(.screenshotTestNow))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(ThemePalette.iceWhite)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        LinearGradient(
                            colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.90)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(width: 424, height: 430, alignment: .top)
        .background {
            LiquidGlassSurface(cornerRadius: 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func optionRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}
