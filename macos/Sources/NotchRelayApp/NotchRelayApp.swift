import AppKit
import SwiftUI

@main
struct NotchRelayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let bridge = CoreBridge()
    private let notchController = NotchWindowController()
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        notchController.attach(bridge: bridge)
        setupMenuBar()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "arrow.left.arrow.right.circle.fill", accessibilityDescription: "NotchRelay")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "NotchRelay v0.1.0", action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        let toggleHUD = NSMenuItem(title: "Toggle Notch HUD", action: #selector(toggleHUDAction), keyEquivalent: "h")
        toggleHUD.target = self
        menu.addItem(toggleHUD)

        let refreshItem = NSMenuItem(title: "Refresh Usage Now", action: #selector(refreshAction), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let demoItem = NSMenuItem(title: "Toggle Demo Mode", action: #selector(toggleDemoAction), keyEquivalent: "d")
        demoItem.target = self
        menu.addItem(demoItem)

        menu.addItem(.separator())

        let handoffItem = NSMenuItem(title: "Copy Active Handoff", action: #selector(copyActiveAction), keyEquivalent: "c")
        handoffItem.target = self
        menu.addItem(handoffItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit NotchRelay", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    @objc private func toggleHUDAction() {
        notchController.setVisible(!notchController.isVisible)
    }

    @objc private func refreshAction() {
        Task { await bridge.refresh() }
    }

    @objc private func toggleDemoAction() {
        bridge.demoMode.toggle()
        bridge.showToast(bridge.demoMode ? "Demo mode enabled" : "Live local mode enabled")
    }

    @objc private func copyActiveAction() {
        Task { await bridge.triggerHandoff(from: nil, to: nil) }
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
