import Foundation
import Combine
import NotchForgeCore

public final class ModuleManager: ObservableObject {
    public static let shared = ModuleManager()

    @Published public private(set) var runningModules: Set<ToolkitModuleID> = []

    public private(set) var dynamicIslandModule: DynamicIslandModule?
    private var modules: [ToolkitModuleID: ToolkitModule] = [:]
    private var cancellable: AnyCancellable?

    private init() {}

    public func bootstrap(onOpenSettings: @escaping () -> Void) {
        let island = DynamicIslandModule(onOpenSettings: onOpenSettings)
        dynamicIslandModule = island

        modules = [
            .dynamicIsland: island,
            .systemMonitor: SystemMonitorModule.shared,
            .audio: AudioModule.shared,
            .windowManager: WindowManagerModule.shared,
            .input: InputModule.shared,
            .productivity: ProductivityModule.shared,
            .capture: CaptureModule.shared,
            .cacheCleaner: CacheCleanerModule.shared
        ]

        sync(enabled: AppSettings.shared.enabledModules)

        cancellable = AppSettings.shared.$enabledModules
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.sync(enabled: enabled)
            }
    }

    public func sync(enabled: Set<ToolkitModuleID>) {
        var nowRunning = Set<ToolkitModuleID>()
        for id in ToolkitModuleID.allCases {
            guard let module = modules[id] else { continue }
            if enabled.contains(id) {
                if !module.isRunning {
                    module.start()
                }
                nowRunning.insert(id)
            } else {
                if module.isRunning {
                    module.stop()
                }
            }
        }
        runningModules = nowRunning
    }

    public func stopAll() {
        for module in modules.values where module.isRunning {
            module.stop()
        }
        runningModules.removeAll()
    }
}
