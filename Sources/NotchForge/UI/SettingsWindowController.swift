import AppKit
import SwiftUI

public final class SettingsWindowController: NSWindowController {
    public init() {
        let hosting = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: hosting)
        window.title = AppSettings.shared.t("app.name") + " — " + AppSettings.shared.t("tab.modules")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 780, height: 540))
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func present() {
        window?.title = AppSettings.shared.t("app.name") + " — " + AppSettings.shared.t("tab.modules")
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
