import Foundation
import NotchForgeCore

public final class DynamicIslandModule: ToolkitModule {
    public let id: ToolkitModuleID = .dynamicIsland
    public private(set) var isRunning: Bool = false

    public let windowController: NotchWindowController

    public init(onOpenSettings: @escaping () -> Void) {
        self.windowController = NotchWindowController(onOpenSettings: onOpenSettings)
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        NowPlayingService.shared.start()
        windowController.show()
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        IslandState.shared.stopAllTimers()
        NowPlayingService.shared.stop()
        windowController.hide()
    }

    public func toggleExpanded() {
        windowController.toggleExpanded()
    }

    public func showTestHUD() {
        let s = AppSettings.shared
        IslandState.shared.postHUD(
            IslandHUDNotification(
                symbolName: "sparkles",
                title: s.t("island.test_hud_title"),
                subtitle: s.t("island.test_hud_sub"),
                level: 0.72,
                accentColor: .cyan,
                duration: 2.8
            )
        )
    }
}
