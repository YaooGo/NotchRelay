import AppKit
import SwiftUI

enum OnboardingStep: Int, CaseIterable, Identifiable {
    case connect = 0
    case islandHUD = 1
    case handoff = 2

    var id: Int { rawValue }

    @MainActor var shortLabel: String {
        let i18n = LanguageManager.shared
        switch self {
        case .connect: return i18n.t(.stepConnect)
        case .islandHUD: return i18n.t(.stepIsland)
        case .handoff: return i18n.t(.stepHandoff)
        }
    }

    @MainActor var title: String {
        let i18n = LanguageManager.shared
        switch self {
        case .connect: return i18n.t(.welcomeTitle)
        case .islandHUD: return i18n.t(.islandGuideTitle)
        case .handoff: return i18n.t(.handoffGuideTitle)
        }
    }

    @MainActor var subtitle: String {
        let i18n = LanguageManager.shared
        switch self {
        case .connect: return i18n.t(.welcomeSub)
        case .islandHUD: return i18n.t(.islandGuideSub)
        case .handoff: return i18n.t(.handoffGuideSub)
        }
    }
}

@MainActor
final class ConnectionsWindowController: NSObject, ObservableObject, NSWindowDelegate {
    private static let onboardingKey = "notchrelay.hasCompletedOnboarding"

    @Published var isFirstLaunchFlow = false
    @Published var currentStep: OnboardingStep = .connect
    @Published var hoveredAgent: AgentKind?

    var onPreviewHUD: (() -> Void)?
    var onCompleteOnboarding: ((_ openStudio: Bool) -> Void)?

    private var window: NSWindow?
    private weak var attachedBridge: CoreBridge?

    var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: Self.onboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.onboardingKey) }
    }

    func showIfFirstLaunch(bridge: CoreBridge) {
        let forceOnboarding = ProcessInfo.processInfo.environment["NOTCHRELAY_SHOW_ONBOARDING"] == "1"
        guard forceOnboarding || !hasCompletedOnboarding else { return }
        show(bridge: bridge, isFirstLaunch: true, startStep: .connect)
    }

    func show(bridge: CoreBridge, isFirstLaunch: Bool = false, startStep: OnboardingStep = .connect) {
        self.attachedBridge = bridge
        self.isFirstLaunchFlow = isFirstLaunch
        self.currentStep = startStep

        if let existing = window {
            existing.center()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            Task { await bridge.refreshProviders(forceRefresh: true) }
            return
        }

        let contentView = ConnectionsOnboardingView(controller: self, bridge: bridge)
        let hosting = NSHostingView(rootView: contentView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 556),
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

        Task { await bridge.refreshProviders(forceRefresh: true) }
    }

    func goToStep(_ step: OnboardingStep) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            currentStep = step
        }
    }

    func nextStep() {
        if let next = OnboardingStep(rawValue: currentStep.rawValue + 1) {
            goToStep(next)
        } else {
            completeAndClose(openStudio: false)
        }
    }

    func previousStep() {
        if let prev = OnboardingStep(rawValue: currentStep.rawValue - 1) {
            goToStep(prev)
        }
    }

    func completeAndClose(openStudio: Bool = false) {
        let wasFirstLaunch = isFirstLaunchFlow
        hasCompletedOnboarding = true
        window?.orderOut(nil)
        if wasFirstLaunch || openStudio {
            onCompleteOnboarding?(openStudio)
        }
    }

    func windowWillClose(_ notification: Notification) {
        hasCompletedOnboarding = true
    }
}

struct ConnectionsOnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: ConnectionsWindowController
    @ObservedObject var bridge: CoreBridge
    @ObservedObject private var i18n = LanguageManager.shared

    private var guideSymbolName: String {
        if #available(macOS 14.0, *) {
            return "book.pages"
        }
        return "book"
    }

    private var displayedProviders: [ProviderStatus] {
        if !bridge.providers.isEmpty {
            return bridge.providers
        }
        return AgentKind.allCases.map { kind in
            ProviderStatus(
                agent: kind,
                displayName: kind.displayName,
                installed: false,
                binaryPath: nil,
                authenticated: false,
                accountLabel: nil,
                planType: nil,
                quotaSource: "probing",
                rateLimitPrimary: nil,
                rateLimitSecondary: nil,
                loginCommand: nil,
                installCommand: nil,
                error: nil,
                checkedAt: Date()
            )
        }
    }

    private var connectedCount: Int {
        bridge.providers.filter { $0.authenticated && $0.isLiveQuota }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            if controller.isFirstLaunchFlow {
                stepProgressBar
            }

            Group {
                switch controller.currentStep {
                case .connect:
                    connectStepContent
                case .islandHUD:
                    islandGuideStepContent
                case .handoff:
                    handoffGuideStepContent
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let toast = bridge.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(ThemePalette.skyBlue)
                    Text(toast)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .lineLimit(2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemePalette.skyBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ThemePalette.skyBlue.opacity(0.32), lineWidth: 0.7)
                )
            }

            Divider()
                .overlay(ThemePalette.divider(colorScheme))

            footerSection
        }
        .padding(20)
        .frame(width: 540)
        .background {
            LiquidGlassSurface(cornerRadius: 28)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    // MARK: - Header & Step Progress

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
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

                    Text(controller.isFirstLaunchFlow ? controller.currentStep.title : i18n.t(.connectionsTitle))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    if controller.currentStep == .connect && connectedCount > 0 {
                        Text(i18n.fmt(.connectedCountFmt, connectedCount))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(ThemePalette.skyBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                    }
                }

                Text(controller.isFirstLaunchFlow
                     ? controller.currentStep.subtitle
                     : OnboardingStep.connect.subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                languageMenuButton

                if !controller.isFirstLaunchFlow {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            controller.isFirstLaunchFlow = true
                            controller.currentStep = .islandHUD
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: guideSymbolName)
                                .font(.system(size: 10, weight: .semibold))
                            Text(i18n.t(.guide))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(ThemePalette.skyBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.skyBlue.opacity(0.32), lineWidth: 0.7))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open the 3-step NotchRelay quick start guide")
                }

                if controller.currentStep == .connect {
                    Button {
                        Task { await bridge.refreshProviders(forceRefresh: true) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: bridge.isProbingProviders ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                            Text(bridge.isProbingProviders ? i18n.t(.scanning) : i18n.t(.rescan))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(bridge.isProbingProviders)
                    .help("Re-probe official CLIs for fresh account status and quotas")
                }

                Button {
                    controller.completeAndClose(openStudio: false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .frame(width: 24, height: 24)
                        .background(ThemePalette.chipFill(colorScheme), in: Circle())
                        .overlay(Circle().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(i18n.t(.close))
            }
        }
    }

    private var languageMenuButton: some View {
        Menu {
            ForEach(AppLanguage.allCases) { lang in
                Button {
                    i18n.language = lang
                } label: {
                    HStack {
                        Text(lang == .auto ? i18n.t(.menuAutoSystem) : lang.nativeName)
                        if i18n.language == lang {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: "globe")
                    .font(.system(size: 10, weight: .semibold))
                Text(i18n.active.shortCode)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(ThemePalette.primaryText(colorScheme))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5)
            .background(ThemePalette.chipFill(colorScheme), in: Capsule())
            .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(i18n.t(.menuLanguage))
    }

    private var stepProgressBar: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases) { step in
                let isCurrent = controller.currentStep == step
                let isDone = step.rawValue < controller.currentStep.rawValue
                Button {
                    controller.goToStep(step)
                } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(
                                    isCurrent
                                        ? ThemePalette.skyBlue
                                        : (isDone ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.chipFill(colorScheme))
                                )
                            if isDone {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(ThemePalette.iceWhite)
                            } else {
                                Text("\(step.rawValue + 1)")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(isCurrent ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                            }
                        }
                        .frame(width: 18, height: 18)

                        Text(step.shortLabel)
                            .font(.system(size: 10.5, weight: isCurrent ? .bold : .semibold, design: .rounded))
                            .foregroundStyle(isCurrent ? ThemePalette.primaryText(colorScheme) : ThemePalette.secondaryText(colorScheme))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .frame(maxWidth: .infinity)
                    .background(
                        isCurrent ? ThemePalette.selectedRowFill(colorScheme) : ThemePalette.chipFill(colorScheme).opacity(0.65),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            isCurrent ? ThemePalette.skyBlue.opacity(0.55) : ThemePalette.chipBorder(colorScheme),
                            lineWidth: isCurrent ? 0.9 : 0.6
                        )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Step 1: Connect Accounts

    private var connectStepContent: some View {
        VStack(spacing: 10) {
            ForEach(displayedProviders) { provider in
                providerCard(provider)
            }
        }
    }

    // MARK: - Step 2: Dynamic Island & Floating HUD Guide

    private var islandGuideStepContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            guideFeatureCard(
                icon: "hand.tap.fill",
                accent: ThemePalette.skyBlue,
                title: i18n.t(.guideTapTitle),
                detail: i18n.t(.guideTapDesc)
            )

            guideFeatureCard(
                icon: "pin.fill",
                accent: Color(red: 0.16, green: 0.80, blue: 0.56),
                title: i18n.t(.guidePinTitle),
                detail: i18n.t(.guidePinDesc)
            )

            guideFeatureCard(
                icon: "rectangle.3.group.fill",
                accent: ThemePalette.hotPink,
                title: i18n.t(.guideLayoutTitle),
                detail: i18n.t(.guideLayoutDesc)
            )

            // Interactive live preview strip
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ThemePalette.skyBlue)

                Text(i18n.t(.previewHUDPrompt))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))

                Spacer()

                Button {
                    controller.onPreviewHUD?()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(i18n.t(.previewHUD))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(ThemePalette.iceWhite)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(ThemePalette.skyBlue, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(ThemePalette.skyBlue.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ThemePalette.skyBlue.opacity(0.30), lineWidth: 0.7)
            )
        }
    }

    // MARK: - Step 3: Context Handoff Guide

    private var handoffGuideStepContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            guideFeatureCard(
                icon: "list.bullet.rectangle.portrait.fill",
                accent: ThemePalette.skyBlue,
                title: i18n.t(.guideStudioTitle),
                detail: i18n.t(.guideStudioDesc)
            )

            guideFeatureCard(
                icon: "wand.and.stars",
                accent: Color(red: 0.16, green: 0.80, blue: 0.56),
                title: i18n.t(.guideDistillTitle),
                detail: i18n.t(.guideDistillDesc)
            )

            guideFeatureCard(
                icon: "paperplane.fill",
                accent: ThemePalette.hotPink,
                title: i18n.t(.guideDeliverTitle),
                detail: i18n.t(.guideDeliverDesc)
            )

            // Low-Quota Auto-Relay callout
            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ThemePalette.hotPink)

                VStack(alignment: .leading, spacing: 2) {
                    Text(i18n.t(.guideLowQuotaTitle))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    Text(i18n.t(.guideLowQuotaDesc))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ThemePalette.hotPink.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ThemePalette.hotPink.opacity(0.30), lineWidth: 0.7)
            )
        }
    }

    private func guideFeatureCard(icon: String, accent: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.16))
                Circle()
                    .strokeBorder(accent.opacity(0.42), lineWidth: 0.9)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 36, height: 36)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                Text(detail)
                    .font(.system(size: 10.8, weight: .regular))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.75)
        )
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 10) {
            if controller.currentStep == .connect {
                VStack(alignment: .leading, spacing: 3) {
                    Text(i18n.t(.quotaDisplay))
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

                    HStack(spacing: 2) {
                        ForEach(QuotaDisplayMode.allCases) { mode in
                            let selected = bridge.quotaDisplayMode == mode
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                    bridge.quotaDisplayMode = mode
                                }
                            } label: {
                                Text(mode == .remaining ? i18n.t(.remainingPct) : i18n.t(.usedPct))
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        selected
                                            ? AnyShapeStyle(ThemePalette.skyBlue)
                                            : AnyShapeStyle(Color.clear),
                                        in: Capsule()
                                    )
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2.5)
                    .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                }
            } else {
                Button {
                    controller.previousStep()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 10, weight: .semibold))
                        Text(i18n.t(.back))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if !controller.isFirstLaunchFlow {
                Button {
                    controller.completeAndClose(openStudio: false)
                } label: {
                    HStack(spacing: 6) {
                        Text(i18n.t(.done))
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(ThemePalette.iceWhite)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.90)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .shadow(color: ThemePalette.skyBlue.opacity(0.32), radius: 8, y: 3)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if controller.currentStep == .handoff {
                Button {
                    controller.completeAndClose(openStudio: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(i18n.t(.tryStudio))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(ThemePalette.skyBlue)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8.5)
                    .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(ThemePalette.skyBlue.opacity(0.38), lineWidth: 0.8))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    controller.completeAndClose(openStudio: false)
                } label: {
                    HStack(spacing: 6) {
                        Text(i18n.t(.startUsing))
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(ThemePalette.iceWhite)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [ThemePalette.skyBlue, ThemePalette.hotPink.opacity(0.90)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .shadow(color: ThemePalette.skyBlue.opacity(0.32), radius: 8, y: 3)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    controller.completeAndClose(openStudio: false)
                } label: {
                    Text(i18n.t(.skip))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    controller.nextStep()
                } label: {
                    HStack(spacing: 6) {
                        Text(controller.currentStep == .connect ? i18n.t(.nextHowItWorks) : i18n.t(.nextHandoff))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .bold))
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
                    .shadow(color: ThemePalette.skyBlue.opacity(0.32), radius: 8, y: 3)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Provider Card (Step 1)

    private func providerCard(_ provider: ProviderStatus) -> some View {
        let isHovered = controller.hoveredAgent == provider.agent
        let isProbingPlaceholder = provider.quotaSource == "probing" && bridge.isProbingProviders
        let primaryUsed = provider.rateLimitPrimary?.usedPercent ?? 0
        let primaryWarning = provider.rateLimitPrimary != nil && bridge.quotaDisplayMode.isWarning(usedPercent: primaryUsed)

        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        provider.authenticated
                            ? ThemePalette.accentColor(for: provider.agent, isWarning: primaryWarning).opacity(0.16)
                            : ThemePalette.chipFill(colorScheme)
                    )
                Circle()
                    .strokeBorder(
                        provider.authenticated
                            ? ThemePalette.accentColor(for: provider.agent, isWarning: primaryWarning).opacity(0.45)
                            : ThemePalette.chipBorder(colorScheme),
                        lineWidth: 1.0
                    )
                AgentBrandIcon(agent: provider.agent, size: 17)
                    .foregroundStyle(
                        provider.authenticated
                            ? ThemePalette.accentColor(for: provider.agent, isWarning: primaryWarning)
                            : ThemePalette.secondaryText(colorScheme)
                    )
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(provider.displayName)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    statusBadge(for: provider, probing: isProbingPlaceholder)
                }

                Text(subtitleText(for: provider, probing: isProbingPlaceholder))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .lineLimit(1)

                if provider.rateLimitPrimary != nil || provider.rateLimitSecondary != nil {
                    HStack(spacing: 6) {
                        if let primary = provider.rateLimitPrimary {
                            quotaPill(window: primary, fallbackLabel: "5h")
                        }
                        if let secondary = provider.rateLimitSecondary {
                            quotaPill(window: secondary, fallbackLabel: "7d")
                        }
                    }
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 8)

            actionButton(for: provider, probing: isProbingPlaceholder)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            isHovered ? ThemePalette.selectedRowFill(colorScheme) : ThemePalette.chipFill(colorScheme),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    provider.authenticated
                        ? ThemePalette.skyBlue.opacity(isHovered ? 0.42 : 0.22)
                        : ThemePalette.chipBorder(colorScheme),
                    lineWidth: 0.8
                )
        )
        .onHover { inside in
            controller.hoveredAgent = inside ? provider.agent : (controller.hoveredAgent == provider.agent ? nil : controller.hoveredAgent)
        }
    }

    @ViewBuilder
    private func statusBadge(for provider: ProviderStatus, probing: Bool) -> some View {
        if probing {
            Text(i18n.t(.statusChecking))
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        } else if !provider.installed {
            Text(i18n.t(.statusNotInstalled))
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(ThemePalette.chipFill(colorScheme), in: Capsule())
        } else if provider.authenticated {
            let isLive = provider.isLiveQuota
            HStack(spacing: 4) {
                Circle()
                    .fill(isLive ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.tertiaryText(colorScheme))
                    .frame(width: 5.5, height: 5.5)
                Text(isLive ? i18n.t(.statusLiveQuota) : i18n.t(.statusNoLiveQuota))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(isLive ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.secondaryText(colorScheme))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                (isLive ? Color(red: 0.16, green: 0.80, blue: 0.56) : ThemePalette.secondaryText(colorScheme)).opacity(0.14),
                in: Capsule()
            )
        } else {
            Text(i18n.t(.statusSignInNeeded))
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(ThemePalette.hotPink)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(ThemePalette.hotPink.opacity(0.14), in: Capsule())
        }
    }

    private func subtitleText(for provider: ProviderStatus, probing: Bool) -> String {
        if bridge.activeLoginAgent == provider.agent {
            return "Finish signing in via your browser — NotchRelay syncs automatically…"
        }
        if probing {
            return "Detecting local CLI binary and authentication…"
        }
        if !provider.installed {
            if let cmd = provider.installCommand, !cmd.isEmpty {
                return "Install via: \(cmd)"
            }
            return "CLI not found in PATH"
        }
        if !provider.authenticated {
            return "Sign in with your browser to stream real-time quota"
        }

        var parts: [String] = []
        if let acct = provider.accountLabel, !acct.isEmpty {
            parts.append(acct)
        }
        if let plan = provider.planType, !plan.isEmpty {
            parts.append(plan.uppercased())
        }
        switch provider.quotaSource {
        case "live_cli":
            parts.append("via agy usage")
        case "live_rpc":
            parts.append("via codex app-server")
        case "live_oauth":
            parts.append("via Claude OAuth")
        default:
            parts.append("hidden in HUD until active")
        }
        return parts.joined(separator: " · ")
    }

    private func quotaPill(window: RateLimitWindow, fallbackLabel: String) -> some View {
        let mode = bridge.quotaDisplayMode
        let pct = mode.displayPercent(usedPercent: window.usedPercent)
        let warn = mode.isWarning(usedPercent: window.usedPercent)
        let label = window.label?.isEmpty == false
            ? window.label!
            : Formatters.windowLabel(minutes: window.windowMinutes, fallback: fallbackLabel)
        let countdown = Formatters.countdown(until: window.resetsAt)

        return HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))

            Text(String(format: "%.0f%% %@", pct, mode.shortCaption))
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(warn ? ThemePalette.hotPink : ThemePalette.skyBlue)

            if let countdown {
                Text("· \(countdown)")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(ThemePalette.tertiaryText(colorScheme))
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            (warn ? ThemePalette.hotPink : ThemePalette.skyBlue).opacity(0.11),
            in: Capsule()
        )
    }

    @ViewBuilder
    private func actionButton(for provider: ProviderStatus, probing: Bool) -> some View {
        if bridge.activeLoginAgent == provider.agent {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.small)

                if bridge.loginAuthURL != nil {
                    Button {
                        bridge.openCapturedLoginURL()
                    } label: {
                        Text(i18n.t(.browser))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ThemePalette.skyBlue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Re-open the sign-in page in your browser")
                }

                Button {
                    bridge.cancelLogin()
                } label: {
                    Text(i18n.t(.cancel))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        } else if probing {
            ProgressView()
                .controlSize(.small)
                .frame(width: 78)
        } else if !provider.installed {
            Button {
                bridge.copyInstallCommand(for: provider)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(i18n.t(.btnCopyCmd))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(ThemePalette.primaryText(colorScheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        } else if !provider.authenticated {
            Button {
                bridge.launchLogin(for: provider)
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "arrow.up.right.circle.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(i18n.t(.btnSignIn))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .foregroundStyle(ThemePalette.iceWhite)
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(ThemePalette.skyBlue, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Sign in directly in your browser (no Terminal window)")
        } else {
            Button {
                bridge.launchLogin(for: provider)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(i18n.t(.btnSwitch))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Re-authenticate or switch accounts directly in your browser")
        }
    }
}
