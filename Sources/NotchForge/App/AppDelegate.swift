import AppKit
import SwiftUI
import Combine
import NotchForgeCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private lazy var settingsWindow = SettingsWindowController()
    private var statusTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let statusFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()
        PermissionManager.shared.startPolling()
        ModuleManager.shared.bootstrap { [weak self] in
            self?.openSettings()
        }

        let s = AppSettings.shared
        Publishers.CombineLatest4(
            s.$menuBarShowCPU,
            s.$menuBarShowRAM,
            s.$menuBarShowBattery,
            s.$menuBarShowNetwork
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusItemLayout()
            self?.updateStatusButtonTitle()
        }
        .store(in: &cancellables)

        s.$enabledModules
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusItemLayout()
                self?.updateStatusButtonTitle()
            }
            .store(in: &cancellables)

        // Update menu bar readout periodically when System Monitor is enabled.
        statusTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.updateStatusButtonTitle()
        }
        updateStatusItemLayout()
        updateStatusButtonTitle()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        statusTimer?.invalidate()
        PermissionManager.shared.stopPolling()
        ModuleManager.shared.stopAll()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let icon = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "NotchForge")
            icon?.isTemplate = true
            button.image = icon
            button.imagePosition = .imageLeading
            button.alignment = .left
            button.font = statusFont
            button.target = self
            button.action = #selector(togglePopover)
        }
        self.statusItem = item

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 380, height: 556)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                onOpenSettings: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.openSettings()
                },
                onQuit: {
                    NSApp.terminate(nil)
                },
                onDismissPopover: { [weak self] in
                    self?.popover.performClose(nil)
                }
            )
        )
    }

    private func updateStatusItemLayout() {
        guard let item = statusItem else { return }
        guard AppSettings.shared.isModuleEnabled(.systemMonitor) else {
            item.length = NSStatusItem.squareLength
            return
        }
        let template = SystemMonitorModule.shared.menuBarMaxTemplate()
        guard !template.isEmpty else {
            item.length = NSStatusItem.squareLength
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: statusFont]
        let textWidth = (" " + template as NSString).size(withAttributes: attrs).width
        item.length = ceil(textWidth) + 28
    }

    private func updateStatusButtonTitle() {
        guard let button = statusItem?.button else { return }
        if AppSettings.shared.isModuleEnabled(.systemMonitor) {
            let text = SystemMonitorModule.shared.menuBarSummary()
            if text.isEmpty {
                button.attributedTitle = NSAttributedString(string: "")
            } else {
                let attrs: [NSAttributedString.Key: Any] = [.font: statusFont]
                button.attributedTitle = NSAttributedString(string: " \(text)", attributes: attrs)
            }
        } else {
            button.attributedTitle = NSAttributedString(string: "")
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            if AppSettings.shared.isModuleEnabled(.windowManager) {
                WindowManagerModule.shared.refreshWindows()
            }
            if AppSettings.shared.isModuleEnabled(.cacheCleaner) {
                CacheCleanerModule.shared.refreshMemoryBreakdown()
            }
            if AppSettings.shared.isModuleEnabled(.systemMonitor) {
                SystemMonitorModule.shared.sampleOnce()
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    public func openSettings() {
        settingsWindow.present()
    }
}
