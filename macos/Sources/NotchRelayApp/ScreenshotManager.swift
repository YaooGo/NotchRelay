import AppKit
import Foundation
import UniformTypeIdentifiers

/// Immutable snapshot of a completed screenshot ready for clipboard paste, saving, or pinning.
struct CapturedScreenshot: Identifiable {
    let id = UUID()
    let image: NSImage
    let pngData: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let capturedAt: Date

    var dimensionsLabel: String {
        "\(pixelWidth) × \(pixelHeight)"
    }
}

/// Coordinates Shottr-style quick interactive area/window screenshots (`⌥A`),
/// immediate dual-format clipboard copy (PNG + TIFF for universal paste compatibility),
/// optional Liquid Glass floating preview pill, Desktop saving, and screen pinning.
@MainActor
final class ScreenshotManager: ObservableObject {
    private static let hotkeyEnabledKey = "notchrelay.screenshot.hotkeyEnabled"
    private static let shortcutKey = "notchrelay.screenshot.shortcut"
    private static let playSoundKey = "notchrelay.screenshot.playSound"
    private static let showPreviewKey = "notchrelay.screenshot.showPreview"
    private static let omitShadowKey = "notchrelay.screenshot.omitWindowShadow"

    @Published var isCapturing = false
    @Published private(set) var hotkeyState: GlobalHotkeyManager.RegistrationState = .disabled

    @Published var shortcut: ScreenshotShortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                UserDefaults.standard.set(data, forKey: Self.shortcutKey)
            }
            if hasStarted && !isSuspendedForRecording {
                syncHotkeyRegistration()
            }
            onShortcutChanged?()
        }
    }

    @Published var isHotkeyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isHotkeyEnabled, forKey: Self.hotkeyEnabledKey)
            if hasStarted && !isSuspendedForRecording {
                syncHotkeyRegistration()
            }
            onShortcutChanged?()
        }
    }

    @Published var playSound: Bool {
        didSet {
            UserDefaults.standard.set(playSound, forKey: Self.playSoundKey)
        }
    }

    @Published var showFloatingPreview: Bool {
        didSet {
            UserDefaults.standard.set(showFloatingPreview, forKey: Self.showPreviewKey)
        }
    }

    @Published var omitWindowShadow: Bool {
        didSet {
            UserDefaults.standard.set(omitWindowShadow, forKey: Self.omitShadowKey)
        }
    }

    private let hotkeyManager = GlobalHotkeyManager()
    private let previewController = ScreenshotPreviewWindowController()
    private let pinManager = PinnedScreenshotManager()
    private let shortcutWindowController = ScreenshotShortcutWindowController()
    private var activeProcess: Process?
    private var hasStarted = false
    private var isSuspendedForRecording = false

    var onToast: ((String) -> Void)?
    var onShortcutChanged: (() -> Void)?

    var activeShortcutDisplay: String? {
        isHotkeyEnabled ? shortcut.displayString : nil
    }

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.shortcutKey),
           let decoded = try? JSONDecoder().decode(ScreenshotShortcut.self, from: data) {
            self.shortcut = decoded
        } else {
            self.shortcut = .optionA
        }
        if d.object(forKey: Self.hotkeyEnabledKey) == nil {
            self.isHotkeyEnabled = true
        } else {
            self.isHotkeyEnabled = d.bool(forKey: Self.hotkeyEnabledKey)
        }
        if d.object(forKey: Self.playSoundKey) == nil {
            self.playSound = true
        } else {
            self.playSound = d.bool(forKey: Self.playSoundKey)
        }
        if d.object(forKey: Self.showPreviewKey) == nil {
            self.showFloatingPreview = true
        } else {
            self.showFloatingPreview = d.bool(forKey: Self.showPreviewKey)
        }
        self.omitWindowShadow = d.bool(forKey: Self.omitShadowKey)

        hotkeyManager.onTrigger = { [weak self] in
            self?.captureInteractive(delay: 0)
        }
    }

    /// Must be called from `applicationDidFinishLaunching` so the Carbon event dispatcher is ready.
    func start() {
        hasStarted = true
        syncHotkeyRegistration()
        onShortcutChanged?()
    }

    func shutdown() {
        hasStarted = false
        hotkeyManager.unregister()
        hotkeyState = hotkeyManager.state
        if let proc = activeProcess, proc.isRunning {
            proc.terminate()
        }
        activeProcess = nil
        previewController.dismiss(animated: false)
        shortcutWindowController.close()
        pinManager.closeAll()
    }

    func openShortcutSettings() {
        shortcutWindowController.show(manager: self)
    }

    func setShortcut(_ newShortcut: ScreenshotShortcut, enableIfDisabled: Bool = true) {
        let wasSuspended = isSuspendedForRecording
        isSuspendedForRecording = true
        if enableIfDisabled && !isHotkeyEnabled {
            isHotkeyEnabled = true
        }
        shortcut = newShortcut
        isSuspendedForRecording = false
        if hasStarted {
            syncHotkeyRegistration()
        } else if wasSuspended {
            hotkeyState = hotkeyManager.state
        }
        onShortcutChanged?()
        if case .failed = hotkeyState {
            onToast?(LanguageManager.shared.fmt(.screenshotHotkeyConflictToastFmt, newShortcut.displayString))
        } else if isHotkeyEnabled {
            onToast?(LanguageManager.shared.fmt(.screenshotHotkeyUpdatedToastFmt, newShortcut.displayString))
        }
    }

    func suspendHotkeyForRecording() {
        isSuspendedForRecording = true
        hotkeyManager.unregister()
    }

    func resumeHotkeyAfterRecording() {
        isSuspendedForRecording = false
        if hasStarted {
            syncHotkeyRegistration()
        }
    }

    func syncHotkeyRegistration() {
        guard hasStarted else { return }
        if isHotkeyEnabled {
            _ = hotkeyManager.register(shortcut: shortcut)
        } else {
            hotkeyManager.unregister()
        }
        hotkeyState = hotkeyManager.state
    }

    /// Launches interactive area/window screenshot capture (drag for region, Space for window, Esc to cancel).
    /// Immediately copies lossless PNG + TIFF to the system clipboard upon completion.
    func captureInteractive(delay: TimeInterval = 0) {
        guard !isCapturing else { return }
        isCapturing = true
        previewController.dismiss(animated: false)

        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.runScreenCaptureProcess()
            }
        } else {
            runScreenCaptureProcess()
        }
    }

    private func runScreenCaptureProcess() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchrelay-shot-\(UUID().uuidString).png")
        let initialChangeCount = NSPasteboard.general.changeCount

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")

        var args = ["-i", "-t", "png"]
        if !playSound {
            args.append("-x")
        }
        if omitWindowShadow {
            args.append("-o")
        }
        args.append(tempURL.path)
        process.arguments = args
        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe

        self.activeProcess = process

        process.terminationHandler = { [weak self] proc in
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let exitCode = proc.terminationStatus
            DispatchQueue.main.async {
                guard let self else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                self.activeProcess = nil
                self.isCapturing = false
                if exitCode != 0 && !errText.isEmpty {
                    fputs("NotchRelay screencapture error (\(exitCode)): \(errText)\n", stderr)
                }
                self.handleCaptureFinished(tempURL: tempURL, initialChangeCount: initialChangeCount)
            }
        }

        do {
            try process.run()
            try? errPipe.fileHandleForWriting.close()
        } catch {
            try? errPipe.fileHandleForWriting.close()
            self.activeProcess = nil
            self.isCapturing = false
            try? FileManager.default.removeItem(at: tempURL)
            onToast?("Screenshot failed: \(error.localizedDescription)")
        }
    }

    private func handleCaptureFinished(tempURL: URL, initialChangeCount: Int) {
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        var captured: CapturedScreenshot?

        if FileManager.default.fileExists(atPath: tempURL.path),
           let pngData = try? Data(contentsOf: tempURL),
           !pngData.isEmpty,
           let image = NSImage(data: pngData) {
            let (pw, ph) = Self.pixelDimensions(of: image, fallbackData: pngData)
            let shot = CapturedScreenshot(
                image: image,
                pngData: pngData,
                pixelWidth: pw,
                pixelHeight: ph,
                capturedAt: Date()
            )
            copyToClipboard(shot)
            captured = shot
        } else if NSPasteboard.general.changeCount != initialChangeCount,
                  let image = NSImage(pasteboard: NSPasteboard.general),
                  let pngData = Self.encodePNG(from: image) {
            // User held Control while dragging, which directs screencapture straight to clipboard.
            let (pw, ph) = Self.pixelDimensions(of: image, fallbackData: pngData)
            let shot = CapturedScreenshot(
                image: image,
                pngData: pngData,
                pixelWidth: pw,
                pixelHeight: ph,
                capturedAt: Date()
            )
            // Ensure both PNG and TIFF representations are present on the pasteboard.
            copyToClipboard(shot)
            captured = shot
        }

        guard let shot = captured else {
            // User pressed Esc or right-clicked to cancel — exit silently.
            return
        }

        let i18n = LanguageManager.shared
        onToast?(i18n.fmt(.screenshotCopiedToastFmt, shot.dimensionsLabel))

        if showFloatingPreview {
            previewController.show(
                screenshot: shot,
                onCopy: { [weak self] s in
                    self?.copyToClipboard(s)
                    self?.onToast?(LanguageManager.shared.fmt(.screenshotCopiedToastFmt, s.dimensionsLabel))
                },
                onSave: { [weak self] s, askLocation in
                    guard let self else { return false }
                    return self.saveScreenshot(s, askLocation: askLocation) != nil
                },
                onPin: { [weak self] s in
                    self?.pinScreenshot(s)
                }
            )
        }
    }

    /// Writes both lossless PNG and TIFF representations to the system clipboard so pasting
    /// works crisply across WeChat, Slack, Feishu, Orca, Discord, Chrome, Notes, Mail, and IDEs.
    func copyToClipboard(_ shot: CapturedScreenshot) {
        let pasteboard = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setData(shot.pngData, forType: .png)
        if let tiffData = shot.image.tiffRepresentation {
            item.setData(tiffData, forType: .tiff)
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    /// Saves the captured PNG directly to Desktop (default) or via NSSavePanel (`askLocation = true`).
    @discardableResult
    func saveScreenshot(_ shot: CapturedScreenshot, askLocation: Bool = false) -> URL? {
        let filename = Self.defaultFilename(for: shot.capturedAt)
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser

        if askLocation {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = filename
            panel.directoryURL = desktopURL
            panel.canCreateDirectories = true
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let targetURL = panel.url else {
                return nil
            }
            do {
                try shot.pngData.write(to: targetURL, options: .atomic)
                onToast?(LanguageManager.shared.fmt(.screenshotSavedToastFmt, targetURL.lastPathComponent))
                return targetURL
            } catch {
                onToast?("Save failed: \(error.localizedDescription)")
                return nil
            }
        }

        let targetURL = Self.uniqueURL(in: desktopURL, filename: filename)
        do {
            try shot.pngData.write(to: targetURL, options: .atomic)
            onToast?(LanguageManager.shared.fmt(.screenshotSavedToastFmt, targetURL.lastPathComponent))
            return targetURL
        } catch {
            onToast?("Save failed: \(error.localizedDescription)")
            return nil
        }
    }

    func pinScreenshot(_ shot: CapturedScreenshot) {
        pinManager.pin(
            screenshot: shot,
            onCopy: { [weak self] s in
                self?.copyToClipboard(s)
                self?.onToast?(LanguageManager.shared.fmt(.screenshotCopiedToastFmt, s.dimensionsLabel))
            },
            onSave: { [weak self] s, askLocation in
                _ = self?.saveScreenshot(s, askLocation: askLocation)
            }
        )
    }

    // MARK: - Helpers

    private static func pixelDimensions(of image: NSImage, fallbackData: Data) -> (Int, Int) {
        if let rep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (rep.pixelsWide, rep.pixelsHigh)
        }
        if let rep = NSBitmapImageRep(data: fallbackData),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (rep.pixelsWide, rep.pixelsHigh)
        }
        return (max(1, Int(round(image.size.width))), max(1, Int(round(image.size.height))))
    }

    private static func encodePNG(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .png, properties: [:])
    }

    private static func defaultFilename(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "NotchRelay_\(f.string(from: date)).png"
    }

    private static func uniqueURL(in directory: URL, filename: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(filename)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        for idx in 2...999 {
            let next = directory.appendingPathComponent("\(stem)-\(idx).\(ext)")
            if !fm.fileExists(atPath: next.path) {
                candidate = next
                break
            }
        }
        return candidate
    }
}
