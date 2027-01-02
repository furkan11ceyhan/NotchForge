import Foundation
import Combine
import ServiceManagement
import NotchForgeCore

public enum IslandScreenMode: String, CaseIterable, Codable, Identifiable {
    case builtIn
    case active
    case primary

    public var id: String { rawValue }
    public var labelKey: String {
        switch self {
        case .builtIn: return "island.screen.builtin"
        case .active: return "island.screen.main"
        case .primary: return "island.screen.all"
        }
    }
}

public enum SideButtonAction: String, CaseIterable, Codable, Identifiable {
    case none
    case toggleIsland
    case micMute
    case playPause
    case missionControl
    case back
    case forward

    public var id: String { rawValue }

    public func label(lang: AppLanguage) -> String {
        switch self {
        case .none: return lang == .tr ? "Kapalı" : "Disabled"
        case .toggleIsland: return lang == .tr ? "Dinamik Ada Aç/Kapat" : "Toggle Dynamic Island"
        case .micMute: return lang == .tr ? "Mikrofon Sustur" : "Toggle Mic Mute"
        case .playPause: return lang == .tr ? "Oynat / Duraklat" : "Play / Pause"
        case .missionControl: return "Mission Control"
        case .back: return lang == .tr ? "Geri" : "Back"
        case .forward: return lang == .tr ? "İleri" : "Forward"
        }
    }
}

public enum IslandTab: String, CaseIterable, Codable, Identifiable {
    case media
    case shelf
    case controls
    case mirror

    public var id: String { rawValue }

    public var labelKey: String { "island.tab.\(rawValue)" }

    public var symbolName: String {
        switch self {
        case .media: return "music.note"
        case .shelf: return "tray.and.arrow.down.fill"
        case .controls: return "slider.horizontal.3"
        case .mirror: return "camera.fill"
        }
    }
}

public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    private let defaults: UserDefaults
    private var isBootstrapping = true

    // General
    @Published public var language: AppLanguage { didSet { persist("language", language.rawValue) } }
    @Published public var enabledModules: Set<ToolkitModuleID> { didSet { persistCodable("enabledModules", Array(enabledModules.map(\.rawValue))) } }
    @Published public var launchAtLogin: Bool { didSet { persist("launchAtLogin", launchAtLogin); syncLaunchAtLogin() } }

    // Dynamic Island
    @Published public var islandExpandOnHover: Bool { didSet { persist("islandExpandOnHover", islandExpandOnHover) } }
    @Published public var islandExpandOnDrag: Bool { didSet { persist("islandExpandOnDrag", islandExpandOnDrag) } }
    @Published public var islandHideInFullscreen: Bool { didSet { persist("islandHideInFullscreen", islandHideInFullscreen) } }
    @Published public var islandShowCompactLiveActivity: Bool { didSet { persist("islandShowCompactLiveActivity", islandShowCompactLiveActivity) } }
    @Published public var islandHoverDelay: Double { didSet { persist("islandHoverDelay", islandHoverDelay) } }
    @Published public var islandCloseDelay: Double { didSet { persist("islandCloseDelay", islandCloseDelay) } }
    @Published public var islandWidthOffset: Double { didSet { persist("islandWidthOffset", islandWidthOffset) } }
    @Published public var islandHeightOffset: Double { didSet { persist("islandHeightOffset", islandHeightOffset) } }
    @Published public var islandScreenMode: IslandScreenMode { didSet { persist("islandScreenMode", islandScreenMode.rawValue) } }
    @Published public var islandEnabledTabs: [IslandTab] { didSet { persistCodable("islandEnabledTabs", islandEnabledTabs.map(\.rawValue)) } }

    // Focus / Pomodoro Timer Sound
    @Published public var timerSoundEnabled: Bool { didSet { persist("timerSoundEnabled", timerSoundEnabled) } }
    @Published public var timerSoundPreset: TimerSoundPreset { didSet { persist("timerSoundPreset", timerSoundPreset.rawValue) } }
    @Published public var timerSoundVolume: Double { didSet { persist("timerSoundVolume", TimerSoundSynthesizer.clampVolume(timerSoundVolume)) } }
    @Published public var timerSoundRepeatCount: Int { didSet { persist("timerSoundRepeatCount", TimerSoundSynthesizer.clampRepeatCount(timerSoundRepeatCount)) } }

    // System Monitor
    @Published public var menuBarShowCPU: Bool { didSet { persist("menuBarShowCPU", menuBarShowCPU) } }
    @Published public var menuBarShowRAM: Bool { didSet { persist("menuBarShowRAM", menuBarShowRAM) } }
    @Published public var menuBarShowBattery: Bool { didSet { persist("menuBarShowBattery", menuBarShowBattery) } }
    @Published public var menuBarShowNetwork: Bool { didSet { persist("menuBarShowNetwork", menuBarShowNetwork) } }
    @Published public var cpuAlertThreshold: Double { didSet { persist("cpuAlertThreshold", cpuAlertThreshold) } }
    @Published public var ramAlertThreshold: Double { didSet { persist("ramAlertThreshold", ramAlertThreshold) } }
    @Published public var lowBatteryAlertThreshold: Double { didSet { persist("lowBatteryAlertThreshold", lowBatteryAlertThreshold) } }

    // Audio
    @Published public var blockAppleMusicAutoLaunch: Bool { didSet { persist("blockAppleMusicAutoLaunch", blockAppleMusicAutoLaunch) } }

    // Window Manager
    @Published public var windowShortcutsEnabled: Bool { didSet { persist("windowShortcutsEnabled", windowShortcutsEnabled) } }
    @Published public var windowEdgeSnapEnabled: Bool { didSet { persist("windowEdgeSnapEnabled", windowEdgeSnapEnabled) } }
    @Published public var windowGap: Double { didSet { persist("windowGap", windowGap) } }
    @Published public var quitOnLastWindowClose: Bool { didSet { persist("quitOnLastWindowClose", quitOnLastWindowClose) } }
    @Published public var windowSwitcherCmdTabEnabled: Bool { didSet { persist("windowSwitcherCmdTabEnabled", windowSwitcherCmdTabEnabled) } }
    @Published public var dockHoverPreviewEnabled: Bool { didSet { persist("dockHoverPreviewEnabled", dockHoverPreviewEnabled) } }
    @Published public var dockHoverDelay: Double { didSet { persist("dockHoverDelay", dockHoverDelay) } }

    // Input & Power
    @Published public var invertMouseScroll: Bool { didSet { persist("invertMouseScroll", invertMouseScroll) } }
    @Published public var smoothMouseScroll: Bool { didSet { persist("smoothMouseScroll", smoothMouseScroll) } }
    @Published public var disableMouseAcceleration: Bool { didSet { persist("disableMouseAcceleration", disableMouseAcceleration) } }
    @Published public var sideButton3Action: SideButtonAction { didSet { persist("sideButton3Action", sideButton3Action.rawValue) } }
    @Published public var sideButton4Action: SideButtonAction { didSet { persist("sideButton4Action", sideButton4Action.rawValue) } }
    @Published public var snippetsEnabled: Bool { didSet { persist("snippetsEnabled", snippetsEnabled) } }
    @Published public var textSnippets: [TextSnippet] { didSet { persistCodable("textSnippets", textSnippets) } }

    // Productivity
    @Published public var autoCleanURLs: Bool { didSet { persist("autoCleanURLs", autoCleanURLs) } }
    @Published public var clipboardLimit: Int { didSet { persist("clipboardLimit", clipboardLimit) } }

    // Capture
    @Published public var captureSendToShelf: Bool { didSet { persist("captureSendToShelf", captureSendToShelf) } }

    public init(suiteName: String? = nil) {
        let store: UserDefaults
        if let suite = suiteName, !suite.isEmpty, suite != Bundle.main.bundleIdentifier {
            store = UserDefaults(suiteName: suite) ?? .standard
        } else {
            store = .standard
        }
        self.defaults = store

        let savedLang = store.string(forKey: "language").flatMap(AppLanguage.init(rawValue:)) ?? .tr
        self.language = savedLang

        var initialModules: Set<ToolkitModuleID>
        if let rawModules = Self.loadCodable([String].self, key: "enabledModules", from: store) {
            let parsed = Set(rawModules.compactMap(ToolkitModuleID.init(rawValue:)))
            initialModules = parsed.isEmpty ? Set(ToolkitModuleID.allCases) : parsed
        } else {
            initialModules = Set(ToolkitModuleID.allCases)
        }

        if !store.bool(forKey: "migrated_cacheCleaner_v1") {
            initialModules.insert(.cacheCleaner)
            store.set(true, forKey: "migrated_cacheCleaner_v1")
            if let data = try? JSONEncoder().encode(Array(initialModules.map(\.rawValue))) {
                store.set(data, forKey: "enabledModules")
            }
        }
        self.enabledModules = initialModules

        self.launchAtLogin = store.object(forKey: "launchAtLogin") as? Bool ?? false

        self.islandExpandOnHover = store.object(forKey: "islandExpandOnHover") as? Bool ?? true
        self.islandExpandOnDrag = store.object(forKey: "islandExpandOnDrag") as? Bool ?? true
        self.islandHideInFullscreen = store.object(forKey: "islandHideInFullscreen") as? Bool ?? false
        self.islandShowCompactLiveActivity = store.object(forKey: "islandShowCompactLiveActivity") as? Bool ?? false
        self.islandHoverDelay = store.object(forKey: "islandHoverDelay") as? Double ?? 0.14
        self.islandCloseDelay = store.object(forKey: "islandCloseDelay") as? Double ?? 0.45
        self.islandWidthOffset = store.object(forKey: "islandWidthOffset") as? Double ?? 0
        self.islandHeightOffset = store.object(forKey: "islandHeightOffset") as? Double ?? 0
        self.islandScreenMode = store.string(forKey: "islandScreenMode").flatMap(IslandScreenMode.init(rawValue:)) ?? .builtIn

        if let rawTabs = Self.loadCodable([String].self, key: "islandEnabledTabs", from: store) {
            let parsed = rawTabs.compactMap(IslandTab.init(rawValue:))
            self.islandEnabledTabs = parsed.isEmpty ? IslandTab.allCases : parsed
        } else {
            self.islandEnabledTabs = IslandTab.allCases
        }

        self.timerSoundEnabled = store.object(forKey: "timerSoundEnabled") as? Bool ?? true
        self.timerSoundPreset = store.string(forKey: "timerSoundPreset").flatMap(TimerSoundPreset.init(rawValue:)) ?? .pomodoroBell
        let savedTimerVol = store.object(forKey: "timerSoundVolume") as? Double ?? 0.85
        self.timerSoundVolume = TimerSoundSynthesizer.clampVolume(savedTimerVol)
        let savedTimerRepeat = store.object(forKey: "timerSoundRepeatCount") as? Int ?? 2
        self.timerSoundRepeatCount = TimerSoundSynthesizer.clampRepeatCount(savedTimerRepeat)

        self.menuBarShowCPU = store.object(forKey: "menuBarShowCPU") as? Bool ?? true
        self.menuBarShowRAM = store.object(forKey: "menuBarShowRAM") as? Bool ?? false
        self.menuBarShowBattery = store.object(forKey: "menuBarShowBattery") as? Bool ?? false
        self.menuBarShowNetwork = store.object(forKey: "menuBarShowNetwork") as? Bool ?? false
        self.cpuAlertThreshold = store.object(forKey: "cpuAlertThreshold") as? Double ?? 90
        self.ramAlertThreshold = store.object(forKey: "ramAlertThreshold") as? Double ?? 88
        self.lowBatteryAlertThreshold = store.object(forKey: "lowBatteryAlertThreshold") as? Double ?? 15

        self.blockAppleMusicAutoLaunch = store.object(forKey: "blockAppleMusicAutoLaunch") as? Bool ?? true

        self.windowShortcutsEnabled = store.object(forKey: "windowShortcutsEnabled") as? Bool ?? true
        self.windowEdgeSnapEnabled = store.object(forKey: "windowEdgeSnapEnabled") as? Bool ?? true
        self.windowGap = store.object(forKey: "windowGap") as? Double ?? 6
        self.quitOnLastWindowClose = store.object(forKey: "quitOnLastWindowClose") as? Bool ?? false
        self.windowSwitcherCmdTabEnabled = store.object(forKey: "windowSwitcherCmdTabEnabled") as? Bool ?? true
        self.dockHoverPreviewEnabled = store.object(forKey: "dockHoverPreviewEnabled") as? Bool ?? true
        self.dockHoverDelay = store.object(forKey: "dockHoverDelay") as? Double ?? 0.20

        self.invertMouseScroll = store.object(forKey: "invertMouseScroll") as? Bool ?? false
        self.smoothMouseScroll = store.object(forKey: "smoothMouseScroll") as? Bool ?? true
        self.disableMouseAcceleration = store.object(forKey: "disableMouseAcceleration") as? Bool ?? false
        self.sideButton3Action = store.string(forKey: "sideButton3Action").flatMap(SideButtonAction.init(rawValue:)) ?? .back
        self.sideButton4Action = store.string(forKey: "sideButton4Action").flatMap(SideButtonAction.init(rawValue:)) ?? .forward
        self.snippetsEnabled = store.object(forKey: "snippetsEnabled") as? Bool ?? true
        self.textSnippets = Self.loadCodable([TextSnippet].self, key: "textSnippets", from: store) ?? TextSnippet.defaults

        self.autoCleanURLs = store.object(forKey: "autoCleanURLs") as? Bool ?? true
        self.clipboardLimit = store.object(forKey: "clipboardLimit") as? Int ?? 40
        self.captureSendToShelf = store.object(forKey: "captureSendToShelf") as? Bool ?? true

        self.isBootstrapping = false
    }

    public func t(_ key: String) -> String {
        L10n.t(key, lang: language)
    }

    public func isModuleEnabled(_ id: ToolkitModuleID) -> Bool {
        enabledModules.contains(id)
    }

    public func setModule(_ id: ToolkitModuleID, enabled: Bool) {
        if enabled {
            enabledModules.insert(id)
        } else {
            enabledModules.remove(id)
        }
    }

    public func applyPreset(_ preset: ModulePreset) {
        enabledModules = preset.modules
    }

    public func isTabEnabled(_ tab: IslandTab) -> Bool {
        islandEnabledTabs.contains(tab)
    }

    public func setTab(_ tab: IslandTab, enabled: Bool) {
        if enabled {
            if !islandEnabledTabs.contains(tab) {
                islandEnabledTabs.append(tab)
                islandEnabledTabs.sort { IslandTab.allCases.firstIndex(of: $0)! < IslandTab.allCases.firstIndex(of: $1)! }
            }
        } else if islandEnabledTabs.count > 1 {
            islandEnabledTabs.removeAll { $0 == tab }
        }
    }

    private func persist(_ key: String, _ value: Any) {
        guard !isBootstrapping else { return }
        defaults.set(value, forKey: key)
    }

    private func persistCodable<T: Encodable>(_ key: String, _ value: T) {
        guard !isBootstrapping else { return }
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func syncLaunchAtLogin() {
        guard !isBootstrapping else { return }
        if #available(macOS 13.0, *) {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Expected when running an unsigned dev binary outside /Applications.
            }
        }
    }
}
