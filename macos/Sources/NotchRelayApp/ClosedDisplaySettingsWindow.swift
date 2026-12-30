import AppKit
import SwiftUI

/// Floating Liquid Glass window for configuring Closed-Display Keep-Awake
/// (`Allow closed-display sleep = Off`), session duration, instant passwordless helper,
/// and hardware safety fail-safes.
@MainActor
final class ClosedDisplaySettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(manager: ClosedDisplaySleepManager) {
        if let existing = window {
            existing.center()
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }

        let contentView = ClosedDisplaySettingsView(
            manager: manager,
            onClose: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 452, height: 604),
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
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
    }

    func close() {
        window?.orderOut(nil)
    }
}

private struct ClosedDisplaySettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var manager: ClosedDisplaySleepManager
    @ObservedObject private var i18n = LanguageManager.shared

    let onClose: () -> Void

    private var activeGreen: Color {
        Color(red: 0.16, green: 0.80, blue: 0.56)
    }

    private var statusBadgeColor: Color {
        manager.isActive ? activeGreen : ThemePalette.secondaryText(colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            mainToggleCard
            durationSection
            helperSection
            safetySection
            lockSafeNoticeStrip
            thermalNoticeStrip
        }
        .padding(18)
        .frame(width: 452)
        .background {
            LiquidGlassSurface(cornerRadius: 20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 9) {
            Image(systemName: manager.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(manager.isActive ? activeGreen : ThemePalette.skyBlue)
                .frame(width: 30, height: 30)
                .background(
                    (manager.isActive ? activeGreen : ThemePalette.skyBlue).opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1.5) {
                Text(i18n.t(.sleepSettingsTitle))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                Text(i18n.t(.sleepSettingsSubtitle))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            HStack(spacing: 4.5) {
                Circle()
                    .fill(statusBadgeColor)
                    .frame(width: 6.5, height: 6.5)
                Text(manager.isActive ? i18n.t(.sleepStatusOn) : i18n.t(.sleepStatusOff))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(statusBadgeColor)
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(statusBadgeColor.opacity(0.14), in: Capsule())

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
            .help(i18n.t(.close))
        }
    }

    // MARK: - Hero Toggle Card

    private var mainToggleCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(i18n.t(.sleepHeroLabel))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ThemePalette.primaryText(colorScheme))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if manager.powerSnapshot.hasBattery {
                    HStack(spacing: 3) {
                        Image(systemName: manager.powerSnapshot.isOnACPower ? "bolt.fill" : "battery.75")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("\(manager.powerSnapshot.batteryPercent)%")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                if manager.isActive {
                    if let countdown = manager.formattedRemainingTime {
                        Label(countdown, systemImage: "timer")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(activeGreen)
                    } else {
                        Text(i18n.t(.sleepActiveIndefiniteHint))
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundStyle(activeGreen)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(i18n.t(.sleepInactiveHint))
                        .font(.system(size: 10.2, weight: .medium))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    if manager.isActive {
                        Button {
                            manager.lockScreenAndKeepAwake()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(i18n.t(.sleepLockScreenBtn))
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(ThemePalette.skyBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .background(ThemePalette.skyBlue.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(ThemePalette.skyBlue.opacity(0.36), lineWidth: 0.7))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(manager.isBusy)
                        .help(i18n.t(.sleepLockScreenHelp))
                    }

                    Button {
                        manager.toggle()
                    } label: {
                        HStack(spacing: 5.5) {
                            if manager.isBusy {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: manager.isActive ? "stop.fill" : "play.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            Text(manager.isActive ? i18n.t(.sleepTurnOffBtn) : i18n.t(.sleepTurnOnBtn))
                                .font(.system(size: 11.2, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(ThemePalette.iceWhite)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7.5)
                        .background(
                            manager.isActive
                                ? LinearGradient(
                                    colors: [ThemePalette.hotPink, ThemePalette.pinkHighlight.opacity(0.92)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : LinearGradient(
                                    colors: [ThemePalette.skyBlue, activeGreen],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                            in: Capsule()
                        )
                        .shadow(
                            color: (manager.isActive ? ThemePalette.hotPink : ThemePalette.skyBlue).opacity(0.28),
                            radius: 7,
                            y: 3
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isBusy)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            manager.isActive ? activeGreen.opacity(0.10) : ThemePalette.chipFill(colorScheme),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    manager.isActive ? activeGreen.opacity(0.36) : ThemePalette.chipBorder(colorScheme),
                    lineWidth: 0.8
                )
        )
    }

    // MARK: - Session Duration Presets

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(i18n.t(.sleepDurationSection))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(SleepKeepAwakeDuration.allCases) { duration in
                    let isSelected = (manager.isActive ? manager.activeDuration : manager.defaultDuration) == duration
                    Button {
                        manager.setSessionDuration(duration)
                    } label: {
                        Text(duration.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(isSelected ? ThemePalette.iceWhite : ThemePalette.primaryText(colorScheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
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
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? ThemePalette.skyHighlight.opacity(0.55) : ThemePalette.chipBorder(colorScheme),
                                        lineWidth: 0.65
                                    )
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(manager.isBusy)
                }
            }
        }
    }

    // MARK: - Instant Passwordless Helper (Amphetamine Enhancer-style)

    private var helperSection: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle()
                    .fill((manager.hasPasswordlessHelper ? activeGreen : ThemePalette.skyBlue).opacity(0.15))
                Image(systemName: manager.hasPasswordlessHelper ? "bolt.shield.fill" : "key.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(manager.hasPasswordlessHelper ? activeGreen : ThemePalette.skyBlue)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(i18n.t(.sleepHelperTitle))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.primaryText(colorScheme))

                    if manager.hasPasswordlessHelper {
                        Text(i18n.t(.sleepHelperInstalledBadge))
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(activeGreen)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(activeGreen.opacity(0.14), in: Capsule())
                    }
                }
                Text(manager.hasPasswordlessHelper ? i18n.t(.sleepHelperInstalledDesc) : i18n.t(.sleepHelperNotInstalledDesc))
                    .font(.system(size: 9.8, weight: .regular))
                    .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if manager.hasPasswordlessHelper {
                Button {
                    Task { await manager.removePasswordlessHelper() }
                } label: {
                    Text(i18n.t(.sleepHelperRemoveBtn))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(ThemePalette.chipFill(colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.6))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(manager.isBusy)
            } else {
                Button {
                    Task { await manager.installPasswordlessHelper() }
                } label: {
                    Text(i18n.t(.sleepHelperEnableBtn))
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ThemePalette.iceWhite)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(ThemePalette.skyBlue, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(manager.isBusy)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
        )
    }

    // MARK: - Safety Fail-Safes

    private var safetySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(i18n.t(.sleepSafetySection))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(ThemePalette.tertiaryText(colorScheme))

            VStack(spacing: 8) {
                if manager.powerSnapshot.hasBattery {
                    HStack {
                        Text(i18n.t(.sleepBatteryGuardLabel))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ThemePalette.primaryText(colorScheme))

                        Spacer()

                        HStack(spacing: 3) {
                            ForEach(LowBatteryGuardThreshold.allCases) { option in
                                let selected = manager.lowBatteryGuard == option
                                Button {
                                    manager.lowBatteryGuard = option
                                } label: {
                                    Text(option.title)
                                        .font(.system(size: 9.5, weight: selected ? .bold : .medium, design: .rounded))
                                        .foregroundStyle(selected ? ThemePalette.iceWhite : ThemePalette.secondaryText(colorScheme))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            selected ? ThemePalette.skyBlue : Color.clear,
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

                    toggleRow(title: i18n.t(.sleepRestoreOnUnplugLabel), isOn: $manager.restoreOnACUnplug)
                }

                toggleRow(title: i18n.t(.sleepPreventDisplaySleepLabel), isOn: $manager.preventDisplaySleepWhenOpen)
                toggleRow(title: i18n.t(.sleepRestoreOnQuitLabel), isOn: $manager.restoreOnQuit)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(ThemePalette.chipFill(colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ThemePalette.chipBorder(colorScheme), lineWidth: 0.7)
            )
        }
    }

    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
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

    // MARK: - Lock-Safe Reassurance & Thermal Notice

    private var lockSafeNoticeStrip: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ThemePalette.skyBlue)
                .padding(.top, 1)

            Text(i18n.t(.sleepLockSafeNotice))
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemePalette.skyBlue.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ThemePalette.skyBlue.opacity(0.26), lineWidth: 0.65)
        )
    }

    private var thermalNoticeStrip: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ThemePalette.hotPink)
                .padding(.top, 1)

            Text(i18n.t(.sleepThermalNotice))
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(ThemePalette.secondaryText(colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemePalette.hotPink.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ThemePalette.hotPink.opacity(0.26), lineWidth: 0.65)
        )
    }
}
