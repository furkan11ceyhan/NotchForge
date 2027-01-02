import SwiftUI
import NotchForgeCore

public enum SettingsPane: String, CaseIterable, Identifiable {
    case modules
    case island
    case system
    case audio
    case windows
    case input
    case productivity
    case capture
    case cleaner
    case permissions
    case general

    public var id: String { rawValue }

    public var labelKey: String {
        switch self {
        case .modules: return "tab.modules"
        case .island: return "tab.island"
        case .system: return "tab.system"
        case .audio: return "tab.audio"
        case .windows: return "tab.windows"
        case .input: return "tab.input"
        case .productivity: return "tab.productivity"
        case .capture: return "tab.capture"
        case .cleaner: return "tab.cleaner"
        case .permissions: return "tab.permissions"
        case .general: return "tab.general"
        }
    }

    public var symbolName: String {
        switch self {
        case .modules: return "square.grid.2x2.fill"
        case .island: return "capsule.tophalf.filled"
        case .system: return "waveform.path.ecg"
        case .audio: return "speaker.wave.3.fill"
        case .windows: return "uiwindow.split.2x1"
        case .input: return "computermouse.fill"
        case .productivity: return "doc.on.clipboard.fill"
        case .capture: return "viewfinder"
        case .cleaner: return "sparkles"
        case .permissions: return "lock.shield.fill"
        case .general: return "gearshape.fill"
        }
    }
}

public final class SettingsUIState: ObservableObject {
    public static let shared = SettingsUIState()
    @Published public var selectedPane: SettingsPane = .modules
    @Published public var newTrigger: String = ""
    @Published public var newReplacement: String = ""
    private init() {}
}

public struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var manager = ModuleManager.shared
    @ObservedObject var permissions = PermissionManager.shared
    @ObservedObject var cleaner = CacheCleanerModule.shared
    @ObservedObject var soundPlayer = TimerSoundPlayer.shared
    @ObservedObject var ui = SettingsUIState.shared

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $ui.selectedPane) { pane in
                Label(settings.t(pane.labelKey), systemImage: pane.symbolName)
                    .tag(pane)
            }
            .listStyle(.sidebar)
            .frame(minWidth: 185)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch ui.selectedPane {
                    case .modules:
                        modulesPane
                    case .island:
                        islandPane
                    case .system:
                        systemPane
                    case .audio:
                        audioPane
                    case .windows:
                        windowsPane
                    case .input:
                        inputPane
                    case .productivity:
                        productivityPane
                    case .capture:
                        capturePane
                    case .cleaner:
                        cleanerPane
                    case .permissions:
                        permissionsPane
                    case .general:
                        generalPane
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 740, minHeight: 520)
    }

    // MARK: - Module Manager

    private var modulesPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("app.module_manager"))
                .font(.title2.bold())
            Text(settings.t("app.tagline"))
                .foregroundStyle(.secondary)

            // Presets
            VStack(alignment: .leading, spacing: 6) {
                Text(settings.t("preset.title"))
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(ModulePreset.allCases) { preset in
                        Button(settings.t(preset.nameKey)) {
                            settings.applyPreset(preset)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            Divider()

            // Module cards
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(ModuleCatalog.all) { desc in
                    let enabled = settings.isModuleEnabled(desc.id)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: desc.symbolName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(enabled ? Color.accentColor : .secondary)
                            Text(settings.t(desc.nameKey))
                                .font(.headline)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { settings.isModuleEnabled(desc.id) },
                                set: { settings.setModule(desc.id, enabled: $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }

                        Text(settings.t(desc.descriptionKey))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(enabled ? Color.green : Color.secondary.opacity(0.4))
                                .frame(width: 7, height: 7)
                            Text(enabled ? settings.t("app.active") : settings.t("app.unloaded"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(enabled ? .green : .secondary)
                            Spacer()
                            ForEach(desc.requiredPermissions) { perm in
                                Image(systemName: perm.symbolName)
                                    .font(.caption2)
                                    .foregroundStyle(permissions.isGranted(perm) ? .green : .orange)
                                    .help(settings.t(perm.nameKey))
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    // MARK: - Dynamic Island

    private var islandPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("island.title")).font(.title2.bold())
            Text(settings.t("island.desc")).foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button(settings.t("island.toggle_expand")) {
                    manager.dynamicIslandModule?.toggleExpanded()
                }
                .buttonStyle(.borderedProminent)

                Button(settings.t("island.test_hud")) {
                    manager.dynamicIslandModule?.showTestHUD()
                }
                .buttonStyle(.bordered)
            }

            Divider()

            Toggle(settings.t("island.hover_expand"), isOn: $settings.islandExpandOnHover)
            Toggle(settings.t("island.drag_expand"), isOn: $settings.islandExpandOnDrag)
            Toggle(settings.t("island.hide_fullscreen"), isOn: $settings.islandHideInFullscreen)
            Toggle(settings.t("island.compact_wings"), isOn: $settings.islandShowCompactLiveActivity)

            Picker(settings.t("island.screen_mode"), selection: $settings.islandScreenMode) {
                ForEach(IslandScreenMode.allCases) { mode in
                    Text(settings.t(mode.labelKey)).tag(mode)
                }
            }

            HStack {
                Text("\(settings.t("island.hover_delay")): \(String(format: "%.2fs", settings.islandHoverDelay))")
                Slider(value: $settings.islandHoverDelay, in: 0.05...0.6, step: 0.05)
            }
            HStack {
                Text("\(settings.t("island.close_delay")): \(String(format: "%.2fs", settings.islandCloseDelay))")
                Slider(value: $settings.islandCloseDelay, in: 0.10...2.00, step: 0.05)
            }
            HStack {
                Text("\(settings.t("island.width_offset")): \(Int(settings.islandWidthOffset)) px")
                Slider(value: $settings.islandWidthOffset, in: -40...120, step: 2)
            }
            HStack {
                Text("\(settings.t("island.height_offset")): \(Int(settings.islandHeightOffset)) px")
                Slider(value: $settings.islandHeightOffset, in: -6...24, step: 1)
            }

            Divider()
            Text(settings.t("island.active_tabs")).font(.headline)
            HStack(spacing: 14) {
                ForEach(IslandTab.allCases) { tab in
                    Toggle(settings.t(tab.labelKey), isOn: Binding(
                        get: { settings.isTabEnabled(tab) },
                        set: { settings.setTab(tab, enabled: $0) }
                    ))
                }
            }

            Divider()
            Text(settings.t("timer.title")).font(.headline)
            Toggle(settings.t("timer.sound_enabled"), isOn: $settings.timerSoundEnabled)

            Picker(settings.t("timer.sound_choice"), selection: $settings.timerSoundPreset) {
                ForEach(TimerSoundPreset.allCases) { preset in
                    Text(settings.t(preset.labelKey)).tag(preset)
                }
            }
            .disabled(!settings.timerSoundEnabled)

            HStack {
                Text("\(settings.t("timer.sound_volume")): \(Int((settings.timerSoundVolume * 100).rounded()))%")
                Slider(value: $settings.timerSoundVolume, in: 0...1.0, step: 0.05)
                    .disabled(!settings.timerSoundEnabled)
            }

            Picker(settings.t("timer.sound_repeat"), selection: $settings.timerSoundRepeatCount) {
                Text("1x").tag(1)
                Text("2x").tag(2)
                Text("3x").tag(3)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            .disabled(!settings.timerSoundEnabled)

            Button {
                if soundPlayer.isPlaying {
                    soundPlayer.stop()
                } else {
                    soundPlayer.playPreview(preset: settings.timerSoundPreset, volume: settings.timerSoundVolume)
                }
            } label: {
                Label(
                    soundPlayer.isPlaying ? settings.t("timer.sound_stop") : settings.t("timer.sound_preview"),
                    systemImage: soundPlayer.isPlaying ? "stop.fill" : "speaker.wave.2.fill"
                )
            }
            .buttonStyle(.bordered)
            .disabled(!settings.timerSoundEnabled && !soundPlayer.isPlaying)
        }
    }

    // MARK: - System

    private var systemPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.systemMonitor.name")).font(.title2.bold())
            Text(settings.t("sys.menubar_show")).font(.headline)
            Toggle("CPU %", isOn: $settings.menuBarShowCPU)
            Toggle("RAM %", isOn: $settings.menuBarShowRAM)
            Toggle(settings.t("sys.battery"), isOn: $settings.menuBarShowBattery)
            Toggle(settings.t("sys.network"), isOn: $settings.menuBarShowNetwork)

            Divider()
            Text(settings.t("sys.alerts")).font(.headline)
            HStack {
                Text("CPU > \(Int(settings.cpuAlertThreshold))%")
                Slider(value: $settings.cpuAlertThreshold, in: 60...100, step: 5)
            }
            HStack {
                Text("\(settings.t("sys.memory")) > \(Int(settings.ramAlertThreshold))%")
                Slider(value: $settings.ramAlertThreshold, in: 60...98, step: 2)
            }
            HStack {
                Text("\(settings.t("sys.battery")) < \(Int(settings.lowBatteryAlertThreshold))%")
                Slider(value: $settings.lowBatteryAlertThreshold, in: 5...40, step: 5)
            }
        }
    }

    // MARK: - Audio

    private var audioPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.audio.name")).font(.title2.bold())
            Toggle(settings.t("audio.block_apple_music"), isOn: $settings.blockAppleMusicAutoLaunch)
            Text(settings.t("audio.mixer_note"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Windows

    private var windowsPane: some View {
        let shortcutActions: [WindowSnapAction] = [
            .leftHalf, .rightHalf, .topHalf, .bottomHalf,
            .topLeft, .topRight, .bottomLeft, .bottomRight,
            .maximize, .maximizeHeight, .makeLarger, .makeSmaller,
            .center, .restore, .nextDisplay, .previousDisplay
        ]
        return VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.windowManager.name")).font(.title2.bold())

            if !permissions.accessibilityGranted {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(settings.t("win.ax_missing_banner"))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Button(settings.t("win.grant_ax")) {
                            permissions.request(.accessibility)
                            permissions.openSystemSettings(for: .accessibility)
                        }
                        .buttonStyle(.borderedProminent)
                        Button(settings.t("win.refresh")) {
                            permissions.refresh()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(12)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.4), lineWidth: 1))
            }

            Toggle(settings.t("win.shortcuts"), isOn: $settings.windowShortcutsEnabled)

            VStack(alignment: .leading, spacing: 3) {
                Toggle(settings.t("win.cmd_tab_switcher"), isOn: $settings.windowSwitcherCmdTabEnabled)
                Text(settings.t("win.cmd_tab_desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
            }

            VStack(alignment: .leading, spacing: 3) {
                Toggle(settings.t("win.dock_preview"), isOn: $settings.dockHoverPreviewEnabled)
                Text(settings.t("win.dock_preview_desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
                if settings.dockHoverPreviewEnabled {
                    HStack {
                        Text("\(settings.t("win.dock_hover_delay")): \(String(format: "%.2fs", settings.dockHoverDelay))")
                        Slider(value: $settings.dockHoverDelay, in: 0.05...0.60, step: 0.05)
                    }
                    .padding(.leading, 20)
                }
            }

            Divider()

            Toggle(settings.t("win.edge_snap"), isOn: $settings.windowEdgeSnapEnabled)
            Toggle(settings.t("win.quit_last_window"), isOn: $settings.quitOnLastWindowClose)
            HStack {
                Text("Gap: \(Int(settings.windowGap)) px")
                Slider(value: $settings.windowGap, in: 0...24, step: 2)
            }

            Divider()

            Text("Rectangle")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(shortcutActions) { action in
                    HStack {
                        Image(systemName: action.symbolName)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        Text(settings.t(action.labelKey))
                            .font(.caption)
                        Spacer()
                        Text(action.shortcutDisplay)
                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }

    // MARK: - Input & Snippets

    private var inputPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.input.name")).font(.title2.bold())
            Toggle(settings.t("input.invert_scroll"), isOn: $settings.invertMouseScroll)
            Toggle(settings.t("input.smooth_scroll"), isOn: $settings.smoothMouseScroll)
            Toggle(settings.t("input.disable_accel"), isOn: $settings.disableMouseAcceleration)

            Divider()
            Picker(settings.t("input.side_back"), selection: $settings.sideButton3Action) {
                ForEach(SideButtonAction.allCases) { a in
                    Text(a.label(lang: settings.language)).tag(a)
                }
            }
            Picker(settings.t("input.side_forward"), selection: $settings.sideButton4Action) {
                ForEach(SideButtonAction.allCases) { a in
                    Text(a.label(lang: settings.language)).tag(a)
                }
            }

            Divider()
            Toggle(settings.t("input.snippets"), isOn: $settings.snippetsEnabled)
                .font(.headline)

            ForEach(settings.textSnippets) { snippet in
                HStack {
                    Text(snippet.trigger)
                        .font(.system(.body, design: .monospaced).bold())
                        .frame(width: 90, alignment: .leading)
                    Text("→")
                        .foregroundStyle(.secondary)
                    Text(snippet.replacement)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button(role: .destructive) {
                        settings.textSnippets.removeAll { $0.id == snippet.id }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 3)
            }

            HStack {
                TextField(settings.t("input.trigger"), text: $ui.newTrigger)
                    .frame(width: 120)
                TextField(settings.t("input.replacement"), text: $ui.newReplacement)
                Button(settings.t("app.add")) {
                    guard !ui.newTrigger.isEmpty, !ui.newReplacement.isEmpty else { return }
                    settings.textSnippets.append(TextSnippet(trigger: ui.newTrigger, replacement: ui.newReplacement))
                    ui.newTrigger = ""
                    ui.newReplacement = ""
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - Productivity

    private var productivityPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.productivity.name")).font(.title2.bold())
            Toggle(settings.t("prod.auto_clean_url"), isOn: $settings.autoCleanURLs)
            HStack {
                Text("\(settings.t("prod.history_limit")): \(settings.clipboardLimit)")
                Slider(
                    value: Binding(
                        get: { Double(settings.clipboardLimit) },
                        set: { settings.clipboardLimit = Int($0) }
                    ),
                    in: 10...150,
                    step: 5
                )
            }
        }
    }

    // MARK: - Capture

    private var capturePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.capture.name")).font(.title2.bold())
            Toggle(settings.t("cap.send_to_shelf"), isOn: $settings.captureSendToShelf)
        }
    }

    // MARK: - Cache & RAM Cleaner

    private var cleanerPane: some View {
        let mem = cleaner.memoryBreakdown
        return VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("module.cacheCleaner.name")).font(.title2.bold())
            Text(settings.t("module.cacheCleaner.desc")).foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text(settings.t("clean.ram_title")).font(.headline)
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text(settings.t("clean.ram_cached")).font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.2f GB", mem.cachedFilesGB)).font(.title3.monospaced().bold())
                    }
                    VStack(alignment: .leading) {
                        Text(settings.t("clean.ram_purgeable")).font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.2f GB", mem.purgeableGB)).font(.title3.monospaced().bold())
                    }
                    VStack(alignment: .leading) {
                        Text(settings.t("clean.ram_free")).font(.caption).foregroundStyle(.secondary)
                        Text(String(format: "%.2f GB", mem.freeGB)).font(.title3.monospaced().bold())
                    }
                }
                HStack(spacing: 10) {
                    Button(cleaner.isFlushingRAM ? settings.t("clean.cleaning") : settings.t("clean.ram_flush")) {
                        cleaner.flushRAMCache(includeDNS: false)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(cleaner.isFlushingRAM)

                    Button(settings.t("clean.ram_dns_flush")) {
                        cleaner.flushRAMCache(includeDNS: true)
                    }
                    .buttonStyle(.bordered)
                    .disabled(cleaner.isFlushingRAM)

                    Button(settings.t("win.refresh")) {
                        cleaner.refreshMemoryBreakdown()
                    }
                    .buttonStyle(.bordered)
                }
                Text(settings.t("clean.admin_note")).font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

            Divider()

            HStack {
                Text(settings.t("clean.disk_title")).font(.headline)
                Spacer()
                Button(cleaner.isScanning ? settings.t("clean.scanning") : settings.t("clean.scan")) {
                    cleaner.scanAllCaches()
                }
                .buttonStyle(.bordered)
                .disabled(cleaner.isScanning || cleaner.isCleaning)
            }

            ForEach(cleaner.categories) { cat in
                HStack {
                    Toggle(isOn: Binding(
                        get: { cat.isSelected },
                        set: { cleaner.setCategory(cat.id, selected: $0) }
                    )) {
                        Label(settings.t(cat.id.labelKey), systemImage: cat.id.symbolName)
                    }
                    Spacer()
                    Text("\(cat.itemCount) · \(CacheCleanerEngine.formatBytes(cat.bytes))")
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                Button(
                    cleaner.isCleaning
                    ? settings.t("clean.cleaning")
                    : "\(settings.t("clean.clean_selected")) (\(CacheCleanerEngine.formatBytes(cleaner.totalSelectedBytes)))"
                ) {
                    cleaner.cleanSelectedCaches()
                }
                .buttonStyle(.borderedProminent)
                .disabled(cleaner.isCleaning || cleaner.isScanning)

                if let msg = cleaner.lastResultMessage {
                    Label(msg, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            Text(settings.t("clean.safe_note"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Permissions

    private var permissionsPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(settings.t("tab.permissions")).font(.title2.bold())
            ForEach(PermissionKind.allCases) { perm in
                let granted = permissions.isGranted(perm)
                HStack(spacing: 12) {
                    Image(systemName: perm.symbolName)
                        .font(.title3)
                        .foregroundStyle(granted ? .green : .orange)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(settings.t(perm.nameKey)).font(.headline)
                            Text(granted ? settings.t("app.granted") : settings.t("app.missing"))
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background((granted ? Color.green : Color.orange).opacity(0.18), in: Capsule())
                                .foregroundStyle(granted ? .green : .orange)
                        }
                        Text(settings.t(perm.descriptionKey))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !granted {
                        Button(settings.t("app.request_permission")) {
                            permissions.request(perm)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button(settings.t("app.open_settings")) {
                        permissions.openSystemSettings(for: perm)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    // MARK: - General

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(settings.t("tab.general")).font(.title2.bold())
            Picker(settings.t("app.language"), selection: $settings.language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)

            Toggle(settings.t("app.launch_at_login"), isOn: $settings.launchAtLogin)

            Divider()
            Label(settings.t("app.privacy_badge"), systemImage: "lock.shield.fill")
                .foregroundStyle(.green)
            Text("\(settings.t("app.version")): 1.0.0")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
