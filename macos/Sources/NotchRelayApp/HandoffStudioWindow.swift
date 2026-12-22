import AppKit
import SwiftUI

@MainActor
final class HandoffStudioController: NSObject, ObservableObject, NSWindowDelegate {
    @Published var sourceAgent: AgentKind = .agy
    @Published var targetAgent: AgentKind = .codex
    @Published var selectedSessionID: String?
    @Published var userNote: String = ""
    @Published var hoveredSessionID: String?

    private var window: NSWindow?
    private weak var attachedBridge: CoreBridge?
    private var debounceTask: Task<Void, Never>?

    func show(bridge: CoreBridge, source: AgentKind? = nil, target: AgentKind? = nil) {
        self.attachedBridge = bridge

        let available = (bridge.report?.agents ?? []).filter(\.hasActiveQuota).map(\.agent)
        if let source {
            self.sourceAgent = source
        } else if let chosen = bridge.selectedHandoffSource {
            self.sourceAgent = chosen
        } else if let active = bridge.report?.activeSession?.agent {
            self.sourceAgent = active
        } else if let first = available.first {
            self.sourceAgent = first
        }

        if let target, target != self.sourceAgent {
            self.targetAgent = target
        } else if let other = available.first(where: { $0 != self.sourceAgent }) {
            self.targetAgent = other
        } else {
            self.targetAgent = (self.sourceAgent == .agy) ? .codex : .agy
        }

        if let existing = window {
            existing.center()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            reloadSessionsAndPreview()
            return
        }

        let contentView = HandoffStudioView(controller: self, bridge: bridge)
        let hosting = NSHostingView(rootView: contentView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 600),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true
        win.standardWindowButton(.closeButton)?.isHidden = true
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.isMovableByWindowBackground = true
        win.level = .floating
        win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = hosting
        win.center()

        self.window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        reloadSessionsAndPreview()
    }

    func close() {
        debounceTask?.cancel()
        window?.orderOut(nil)
    }

    func selectSource(_ agent: AgentKind) {
        guard sourceAgent != agent else { return }
        sourceAgent = agent
        if targetAgent == agent {
            targetAgent = (agent == .codex) ? .agy : .codex
        }
        selectedSessionID = nil
        reloadSessionsAndPreview()
    }

    func selectTarget(_ agent: AgentKind) {
        guard targetAgent != agent else { return }
        targetAgent = agent
        if sourceAgent == agent {
            sourceAgent = (agent == .agy) ? .codex : .agy
            selectedSessionID = nil
            reloadSessionsAndPreview()
            return
        }
        refreshPreviewNow()
    }

    func swapDirection() {
        let oldSrc = sourceAgent
        sourceAgent = targetAgent
        targetAgent = oldSrc
        selectedSessionID = nil
        reloadSessionsAndPreview()
    }

    func selectSession(_ id: String) {
        guard selectedSessionID != id else { return }
        selectedSessionID = id
        refreshPreviewNow()
    }

    func onUserNoteChanged(_ newValue: String) {
        userNote = newValue
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled else { return }
            self?.refreshPreviewNow()
        }
    }

    func reloadSessionsAndPreview() {
        guard let bridge = attachedBridge else { return }
        let src = sourceAgent
        let dst = targetAgent
        let note = userNote
        Task { [weak self] in
            await bridge.loadRecentSessions(agent: src, limit: 12)
            guard let self, self.sourceAgent == src else { return }
            if self.selectedSessionID == nil || !bridge.recentSessions.contains(where: { $0.id == self.selectedSessionID }) {
                self.selectedSessionID = bridge.recentSessions.first?.id
            }
            await bridge.loadHandoffPreview(
                from: src,
                to: dst,
                sessionID: self.selectedSessionID,
                note: note
            )
        }
    }

    func refreshPreviewNow() {
        guard let bridge = attachedBridge else { return }
        let src = sourceAgent
        let dst = targetAgent
        let sid = selectedSessionID
        let note = userNote
        Task {
            await bridge.loadHandoffPreview(from: src, to: dst, sessionID: sid, note: note)
        }
    }

    func executeDelivery(openTerminal: Bool, writeFile: Bool) {
        guard let bridge = attachedBridge else { return }
        let src = sourceAgent
        let dst = targetAgent
        let sid = selectedSessionID
        let note = userNote
        Task {
            await bridge.triggerHandoff(
                from: src,
                to: dst,
                sessionID: sid,
                note: note,
                openTerminalOverride: openTerminal,
                writeFile: writeFile
            )
        }
    }
}

struct HandoffStudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: HandoffStudioController
    @ObservedObject var bridge: CoreBridge
    @ObservedObject private var i18n = LanguageManager.shared

    private var canLaunchTerminal: Bool {
        controller.targetAgent == .codex || controller.targetAgent == .claude
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 8) {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [ThemePalette.skyBlue, ThemePalette.hotPink],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 9, height: 9)
                    .shadow(color: ThemePalette.skyBlue.opacity(0.65), radius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text(i18n.t(.studioTitle))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    Text(i18n.t(.studioSub))
                        .font(.system(size: 10.5))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }

                Spacer()

                Button {
                    controller.reloadSessionsAndPreview()
                } label: {
                    Image(systemName: bridge.isLoadingSessions || bridge.isDistillingPreview ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .frame(width: 26, height: 26)
                        .background(ThemePalette.chipFill(colorScheme), in: Circle())
                        .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Reload sessions & preview")

                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .frame(width: 26, height: 26)
                        .background(ThemePalette.chipFill(colorScheme), in: Circle())
                        .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Close")
            }

            // Direction Bar: Source -> Target
            HStack(spacing: 8) {
                agentSelectorGroup(
                    label: i18n.t(.fromLabel),
                    selected: controller.sourceAgent,
                    onSelect: { controller.selectSource($0) }
                )

                Button {
                    controller.swapDirection()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ThemePalette.skyBlue)
                        .frame(width: 28, height: 26)
                        .background(ThemePalette.chipFill(colorScheme), in: Circle())
                        .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Swap source and target agents")

                agentSelectorGroup(
                    label: i18n.t(.toLabel),
                    selected: controller.targetAgent,
                    onSelect: { controller.selectTarget($0) }
                )
            }

            // 1. Session Picker
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("1. \(i18n.t(.recentSessions)) · \(controller.sourceAgent.displayName)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                    Spacer()
                    Text("\(bridge.recentSessions.count)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                }

                if bridge.isLoadingSessions && bridge.recentSessions.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(i18n.t(.scanning))
                            .font(.system(size: 11))
                            .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    }
                    .frame(maxWidth: .infinity, minHeight: 74)
                    .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if bridge.recentSessions.isEmpty {
                    Text(i18n.t(.noSessionsFound))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 5) {
                            ForEach(bridge.recentSessions, id: \.id) { sess in
                                sessionRow(sess)
                            }
                        }
                        .padding(5)
                    }
                    .frame(height: 124)
                    .background(
                        (colorScheme == .dark ? Color.black.opacity(0.26) : ThemePalette.iceWhite.opacity(0.30)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
                    )
                }
            }

            // 2. Optional Priority Note
            VStack(alignment: .leading, spacing: 5) {
                Text("2. \(i18n.t(.priorityNote))")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                TextField(
                    i18n.t(.priorityNotePlaceholder),
                    text: Binding(
                        get: { controller.userNote },
                        set: { controller.onUserNoteChanged($0) }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    (colorScheme == .dark ? Color.black.opacity(0.28) : ThemePalette.iceWhite.opacity(0.45)),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
                )
            }

            // 3. Live Distilled Context Preview
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("3. \(i18n.t(.distilledPreview))")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                    if let branch = bridge.handoffPreview?.gitBranch, !branch.isEmpty {
                        Text("⎇ \(branch)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ThemePalette.skyBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                    }

                    if let files = bridge.handoffPreview?.touchedFiles, !files.isEmpty {
                        Text("\(files.count) files")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                    }

                    Spacer()

                    if bridge.isDistillingPreview {
                        ProgressView().controlSize(.mini)
                    } else if let preview = bridge.handoffPreview {
                        let kb = Double(preview.markdown.utf8.count) / 1024.0
                        Text(String(format: "%.1f KB", kb))
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    }
                }

                ScrollView(.vertical, showsIndicators: true) {
                    if let md = bridge.handoffPreview?.markdown, !md.isEmpty {
                        Text(md)
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(ThemePalette.primaryText(colorScheme).opacity(0.90))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    } else {
                        Text(bridge.isDistillingPreview ? i18n.t(.distillingPreview) : i18n.t(.noSessionsFound))
                            .font(.system(size: 11))
                            .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                            .frame(maxWidth: .infinity, minHeight: 120)
                            .padding(10)
                    }
                }
                .frame(height: 170)
                .background(
                    (colorScheme == .dark ? Color.black.opacity(0.32) : ThemePalette.iceWhite.opacity(0.42)),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
                )
            }

            if let toast = bridge.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(ThemePalette.skyBlue)
                    Text(toast)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemePalette.skyBlue.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Footer Delivery Actions
            HStack(spacing: 8) {
                if canLaunchTerminal {
                    Button {
                        controller.executeDelivery(openTerminal: false, writeFile: false)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(i18n.t(.copyPrompt))
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8.5)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(bridge.handoffPreview == nil)
                    .help("Copy clean Markdown bundle to clipboard (paste into Orca, Codex App, or any chat)")
                }

                Button {
                    controller.executeDelivery(openTerminal: false, writeFile: true)
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(i18n.t(.writeMd))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8.5)
                    .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(bridge.handoffPreview == nil)
                .help("Write .notchrelay-handoff.md into workspace and copy to clipboard")

                Spacer()

                if canLaunchTerminal {
                    Button {
                        controller.executeDelivery(openTerminal: true, writeFile: false)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "terminal.fill")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(i18n.fmt(.continueInFmt, controller.targetAgent.shortLabel))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(ThemePalette.iceWhite)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(
                            LinearGradient(
                                colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.90)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Capsule()
                        )
                        .shadow(color: ThemePalette.skyBlue.opacity(0.34), radius: 8, y: 3)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(bridge.handoffPreview == nil)
                    .help("Launch \(controller.targetAgent.displayName) in Terminal/iTerm2 with this context (keeps git status clean)")
                } else {
                    Button {
                        controller.executeDelivery(openTerminal: false, writeFile: false)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(i18n.t(.pasteInAgy))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(ThemePalette.iceWhite)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(
                            LinearGradient(
                                colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.90)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Capsule()
                        )
                        .shadow(color: ThemePalette.skyBlue.opacity(0.34), radius: 8, y: 3)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(bridge.handoffPreview == nil)
                    .help("Copy clean Markdown bundle to clipboard and paste into Antigravity")
                }
            }
        }
        .padding(20)
        .frame(width: 580)
        .background {
            LiquidGlassSurface(cornerRadius: 20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func agentSelectorGroup(label: String, selected: AgentKind, onSelect: @escaping (AgentKind) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

            HStack(spacing: 2) {
                ForEach(AgentKind.allCases) { kind in
                    let isSel = selected == kind
                    Button {
                        onSelect(kind)
                    } label: {
                        Text(kind.shortLabel)
                            .font(.system(size: 10.5, weight: isSel ? .bold : .medium))
                            .foregroundStyle(isSel ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                isSel ? AnyShapeStyle(ThemePalette.skyBlue) : AnyShapeStyle(Color.clear),
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(ThemePalette.chipFill(colorScheme), in: Capsule())
            .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
        }
    }

    private func sessionRow(_ sess: SessionMeta) -> some View {
        let isSelected = controller.selectedSessionID == sess.id
        let isHovered = controller.hoveredSessionID == sess.id
        return Button {
            controller.selectSession(sess.id)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(isSelected ? ThemePalette.skyBlue : ThemePalette.tertiaryText(colorScheme).opacity(0.45))
                    .frame(width: 6.5, height: 6.5)

                VStack(alignment: .leading, spacing: 2) {
                    Text(sess.title.isEmpty ? sess.id : sess.title)
                        .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(Formatters.shortWorkspace(sess.workspace))
                            .lineLimit(1)
                        Text("·")
                        Text(Formatters.relativeAge(sess.updatedAt))
                        if sess.tokens.totalTokens > 0 {
                            Text("·")
                            Text("\(Formatters.tokens(sess.tokens.totalTokens)) tok")
                        }
                    }
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(ThemePalette.skyBlue)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                isSelected
                    ? ThemePalette.skyBlue.opacity(0.16)
                    : (isHovered ? ThemePalette.selectedRowFill(colorScheme) : Color.clear),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? ThemePalette.skyBlue.opacity(0.45) : Color.clear,
                        lineWidth: 0.7
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            controller.hoveredSessionID = inside ? sess.id : (controller.hoveredSessionID == sess.id ? nil : controller.hoveredSessionID)
        }
    }
}
