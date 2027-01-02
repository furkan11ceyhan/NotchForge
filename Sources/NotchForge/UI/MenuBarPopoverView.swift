import SwiftUI
import AppKit
import NotchForgeCore

public enum PopoverSection: String, Identifiable {
    case audio
    case system
    case power
    case windows
    case cleaner
    case tools

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .audio: return "speaker.wave.2"
        case .system: return "cpu"
        case .power: return "bolt.fill"
        case .windows: return "uiwindow.split.2x1"
        case .cleaner: return "sparkles"
        case .tools: return "wrench.and.screwdriver"
        }
    }

    public var titleKey: String {
        switch self {
        case .audio: return "tab.audio"
        case .system: return "tab.system"
        case .power: return "tab.power"
        case .windows: return "tab.windows"
        case .cleaner: return "tab.cleaner"
        case .tools: return "tab.tools"
        }
    }
}

public final class PopoverUIState: ObservableObject {
    public static let shared = PopoverUIState()
    @Published public var selectedSection: PopoverSection = .power
    @Published public var showEnergyApps: Bool = false
    private init() {}
}

private enum DarkTheme {
    static let background = Color(red: 0.067, green: 0.071, blue: 0.078)     // #111214
    static let card = Color(red: 0.102, green: 0.106, blue: 0.118)           // #1A1B1E
    static let cardElevated = Color(red: 0.135, green: 0.141, blue: 0.157)   // #222428
    static let border = Color.white.opacity(0.08)
    static let divider = Color.white.opacity(0.07)
    static let activeFill = Color(red: 0.110, green: 0.192, blue: 0.322)     // #1C3152
    static let activeBorder = Color(red: 0.239, green: 0.478, blue: 0.851)   // #3D7AD9
    static let activeIcon = Color(red: 0.306, green: 0.569, blue: 1.0)       // #4E91FF
    static let green = Color(red: 0.353, green: 0.847, blue: 0.420)          // #5AD86B
    static let orange = Color(red: 1.0, green: 0.659, blue: 0.298)           // #FFA84C
    static let pink = Color(red: 1.0, green: 0.290, blue: 0.451)             // #FF4A73
    static let cyan = Color(red: 0.25, green: 0.82, blue: 1.0)
}

private struct AreaSparklineView: View {
    let values: [Double]
    let maxValue: Double
    let color: Color
    let referenceLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(referenceLabel)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.55))
                GeometryReader { geo in
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                        p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                    }
                    .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                .frame(height: 6)
            }

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let safeMax = max(0.1, maxValue)
                let pts = normalize(values, width: w, height: h, maxVal: safeMax)

                ZStack {
                    // Subtle filled area under curve
                    Path { path in
                        guard let first = pts.first else { return }
                        path.move(to: CGPoint(x: first.x, y: h))
                        path.addLine(to: first)
                        for pt in pts.dropFirst() {
                            path.addLine(to: pt)
                        }
                        if let last = pts.last {
                            path.addLine(to: CGPoint(x: last.x, y: h))
                        }
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.28), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Crisp top line
                    Path { path in
                        guard let first = pts.first else { return }
                        path.move(to: first)
                        for pt in pts.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 36)
        }
    }

    private func normalize(_ raw: [Double], width: CGFloat, height: CGFloat, maxVal: Double) -> [CGPoint] {
        let series: [Double]
        if raw.count >= 2 {
            series = raw
        } else if let only = raw.first {
            series = [only, only]
        } else {
            series = [0, 0]
        }
        let stepX = width / CGFloat(max(1, series.count - 1))
        return series.enumerated().map { idx, v in
            let ratio = max(0, min(1, v / maxVal))
            let y = height - CGFloat(ratio) * (height - 4) - 2
            return CGPoint(x: CGFloat(idx) * stepX, y: y)
        }
    }
}

public struct MenuBarPopoverView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var manager = ModuleManager.shared
    @ObservedObject var sys = SystemMonitorModule.shared
    @ObservedObject var audio = AudioModule.shared
    @ObservedObject var win = WindowManagerModule.shared
    @ObservedObject var input = InputModule.shared
    @ObservedObject var prod = ProductivityModule.shared
    @ObservedObject var capture = CaptureModule.shared
    @ObservedObject var cleaner = CacheCleanerModule.shared
    @ObservedObject var shelf = SharedShelfStore.shared
    @ObservedObject var permissions = PermissionManager.shared
    @ObservedObject var ui = PopoverUIState.shared

    public var onOpenSettings: () -> Void
    public var onQuit: () -> Void
    public var onDismissPopover: () -> Void

    public init(
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void,
        onDismissPopover: @escaping () -> Void = {}
    ) {
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        self.onDismissPopover = onDismissPopover
    }

    private var availableSections: [PopoverSection] {
        var list: [PopoverSection] = []
        if settings.isModuleEnabled(.audio) { list.append(.audio) }
        if settings.isModuleEnabled(.systemMonitor) {
            list.append(.system)
            list.append(.power)
        }
        if settings.isModuleEnabled(.windowManager) { list.append(.windows) }
        if settings.isModuleEnabled(.cacheCleaner) { list.append(.cleaner) }
        if settings.isModuleEnabled(.productivity) || settings.isModuleEnabled(.capture) || settings.isModuleEnabled(.input) {
            list.append(.tools)
        }
        return list.isEmpty ? [.tools] : list
    }

    public var body: some View {
        let activeSection = availableSections.contains(ui.selectedSection)
            ? ui.selectedSection
            : (availableSections.contains(.power) ? .power : availableSections[0])

        VStack(spacing: 12) {
            // Minimalist centered emblem header
            ZStack {
                HStack(spacing: 6) {
                    Image(systemName: "capsule.tophalf.filled")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }

                HStack {
                    Button {
                        settings.language = settings.language == .tr ? .en : .tr
                    } label: {
                        Text(settings.language.rawValue.uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(DarkTheme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(DarkTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if settings.isModuleEnabled(.dynamicIsland) {
                        Button {
                            manager.dynamicIslandModule?.toggleExpanded()
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DarkTheme.cyan)
                                .padding(6)
                                .background(DarkTheme.card, in: Circle())
                                .overlay(Circle().strokeBorder(DarkTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help(settings.t("island.toggle_expand"))
                    }
                }
            }
            .padding(.top, 2)

            // Icon-only segmented pill bar matching reference screenshot
            HStack(spacing: 4) {
                ForEach(availableSections) { sec in
                    let isSelected = activeSection == sec
                    Button {
                        ui.selectedSection = sec
                        if sec == .audio { audio.refreshAll() }
                        if sec == .windows { win.refreshWindows() }
                        if sec == .cleaner { cleaner.refreshMemoryBreakdown() }
                    } label: {
                        Image(systemName: sec.symbolName)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? DarkTheme.activeIcon : Color.white.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? DarkTheme.activeFill : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? DarkTheme.activeBorder : Color.clear, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(settings.t(sec.titleKey))
                }
            }
            .padding(4)
            .background(DarkTheme.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(DarkTheme.border, lineWidth: 1))

            // Section label header
            HStack {
                Text(settings.t(activeSection.titleKey).uppercased(with: Locale(identifier: settings.language == .tr ? "tr_TR" : "en_US")))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .tracking(0.6)
                Spacer()
                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)

            // Main scrollable card content
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    switch activeSection {
                    case .power:
                        powerCardView
                    case .system:
                        systemCardView
                    case .audio:
                        audioCardView
                    case .windows:
                        windowsCardView
                    case .cleaner:
                        cleanerCardView
                    case .tools:
                        toolsCardView
                    }
                }
            }

            // Bottom dual action buttons ([⚙ Ayarlar] | [⏻ Çık])
            HStack(spacing: 10) {
                Button {
                    onOpenSettings()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13))
                        Text(settings.t("app.settings_short"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(DarkTheme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DarkTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    onQuit()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "power")
                            .font(.system(size: 13))
                        Text(settings.t("app.quit"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(DarkTheme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DarkTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 380, height: 556)
        .background(DarkTheme.background)
        .preferredColorScheme(.dark)
    }

    // MARK: - Power Card (matching user's reference design)

    private var powerCardView: some View {
        let s = sys.snapshot
        let batteryRatio = s.hasBattery ? Double(s.batteryPercent) / 100.0 : 1.0
        let batColor = s.isCharging ? DarkTheme.green : (s.batteryPercent <= 20 ? DarkTheme.pink : DarkTheme.green)
        let sysWatts = s.systemPowerWatts ?? s.batteryPowerWatts
        let powerMax = max(20.0, (sys.powerHistory.max() ?? 0) * 1.25)

        let remainingText: String = {
            if s.isCharging, let full = s.timeToFullMinutes {
                return BatteryTelemetryMath.formatRemainingTime(minutes: full)
            }
            if !s.isPluggedIn, let empty = s.timeRemainingMinutes {
                return BatteryTelemetryMath.formatRemainingTime(minutes: empty)
            }
            if s.isPluggedIn && s.batteryPercent >= 99 {
                return settings.t("pwr.full")
            }
            return settings.t("pwr.calculating")
        }()

        let batterySubtitle: String = {
            if s.isCharging { return settings.t("sys.charging") }
            if s.isPluggedIn { return settings.t("sys.plugged_in") }
            return settings.t("sys.on_battery")
        }()

        return darkCard {
            VStack(spacing: 0) {
                // Battery % + progress bar + green sparkline
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: s.isCharging ? "battery.100.bolt" : "battery.75")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.65))
                        Text(settings.t("sys.battery"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.1))
                                Capsule()
                                    .fill(batColor)
                                    .frame(width: max(6, geo.size.width * max(0, min(1, batteryRatio))))
                            }
                        }
                        .frame(height: 6)
                        .padding(.horizontal, 6)

                        Text(s.hasBattery ? "\(s.batteryPercent)%" : "AC")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    AreaSparklineView(
                        values: sys.batteryHistory.isEmpty ? [Double(s.batteryPercent)] : sys.batteryHistory,
                        maxValue: 100,
                        color: batColor,
                        referenceLabel: "100%"
                    )
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)

                rowDivider

                // Expandable: Apps using significant energy
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            ui.showEnergyApps.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: ui.showEnergyApps ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                            Text(settings.t("pwr.significant_energy"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.82))
                            Spacer()
                            if !s.topEnergyApps.isEmpty {
                                Text("\(s.topEnergyApps.count)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if ui.showEnergyApps {
                        if s.topEnergyApps.isEmpty {
                            Text(settings.t("pwr.no_high_energy"))
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.45))
                                .padding(.leading, 16)
                        } else {
                            ForEach(s.topEnergyApps) { app in
                                HStack {
                                    Text(app.name)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white.opacity(0.78))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.1f%% CPU", app.cpuPercent))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(DarkTheme.orange)
                                }
                                .padding(.leading, 16)
                            }
                        }
                    }
                }
                .padding(.vertical, 11)
                .padding(.horizontal, 14)

                rowDivider

                // Battery temperature
                infoRow(
                    symbol: "thermometer.medium",
                    symbolColor: .white.opacity(0.55),
                    title: settings.t("pwr.battery_temp"),
                    subtitle: nil,
                    value: s.batteryTemperatureC.map { String(format: "%.0f °C", $0) } ?? "—"
                )

                rowDivider

                // System Power Watts + orange sparkline
                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(DarkTheme.orange)
                            .frame(width: 18)
                        Text(settings.t("pwr.system_power"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                        Spacer()
                        Text(sysWatts.map { BatteryTelemetryMath.formatWatts($0, lang: settings.language) } ?? "—")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    AreaSparklineView(
                        values: sys.powerHistory.isEmpty ? [sysWatts ?? 0] : sys.powerHistory,
                        maxValue: powerMax,
                        color: DarkTheme.orange,
                        referenceLabel: "\(Int(powerMax.rounded())) W"
                    )
                }
                .padding(.vertical, 11)
                .padding(.horizontal, 14)

                rowDivider

                // Battery Power (on battery / charging)
                infoRow(
                    symbol: "battery.100",
                    symbolColor: .white.opacity(0.65),
                    title: settings.t("sys.battery"),
                    subtitle: batterySubtitle,
                    value: s.batteryPowerWatts.map { BatteryTelemetryMath.formatWatts($0, lang: settings.language) } ?? "—"
                )

                rowDivider

                // Remaining Battery Time
                infoRow(
                    symbol: "clock",
                    symbolColor: DarkTheme.green,
                    title: settings.t("pwr.remaining_time"),
                    subtitle: settings.t("pwr.system_estimate"),
                    value: remainingText
                )

                rowDivider

                // Battery Health & Cycle Count
                infoRow(
                    symbol: "heart.fill",
                    symbolColor: DarkTheme.pink,
                    title: settings.t("pwr.battery_health"),
                    subtitle: s.batteryCycleCount.map { "\($0) \(settings.t("pwr.cycles_suffix"))" },
                    value: s.batteryHealthPercent.map { "\($0)%" } ?? "—"
                )
            }
        }
    }

    // MARK: - System Card

    private var systemCardView: some View {
        let s = sys.snapshot
        return darkCard {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "cpu")
                            .foregroundStyle(DarkTheme.cyan)
                        Text("CPU")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(String(format: "%.1f%%", s.cpuUsagePercent))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    AreaSparklineView(values: sys.cpuHistory, maxValue: 100, color: DarkTheme.cyan, referenceLabel: "100%")
                }
                .padding(14)

                rowDivider

                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "memorychip")
                            .foregroundStyle(.purple)
                        Text(settings.t("sys.memory"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(String(format: "%.1f / %.0f GB", s.memoryUsedGB, s.memoryTotalGB))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                    }
                    AreaSparklineView(values: sys.ramHistory, maxValue: 100, color: .purple, referenceLabel: "100%")
                }
                .padding(14)

                if let gpu = s.gpuUsagePercent {
                    rowDivider
                    infoRow(symbol: "rectangle.3.group", symbolColor: .indigo, title: "GPU", subtitle: nil, value: String(format: "%.1f%%", gpu))
                }

                rowDivider

                infoRow(symbol: "arrow.down.circle.fill", symbolColor: DarkTheme.cyan, title: "Download", subtitle: settings.t("sys.network"), value: s.formattedDownSpeed)
                rowDivider
                infoRow(symbol: "arrow.up.circle.fill", symbolColor: DarkTheme.orange, title: "Upload", subtitle: settings.t("sys.network"), value: s.formattedUpSpeed)
            }
        }
    }

    // MARK: - Audio Card

    private var audioCardView: some View {
        darkCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(settings.t("audio.master_volume"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text("\(Int(audio.masterVolume * 100))%")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Slider(value: Binding(get: { audio.masterVolume }, set: { audio.setMasterVolume($0) }), in: 0...1)
                    .tint(DarkTheme.activeIcon)

                HStack {
                    Button {
                        audio.toggleMicMute()
                    } label: {
                        Label(
                            audio.isMicMuted ? settings.t("audio.mic_muted") : settings.t("audio.mic_live"),
                            systemImage: audio.isMicMuted ? "mic.slash.fill" : "mic.fill"
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(audio.isMicMuted ? .white : .white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(audio.isMicMuted ? DarkTheme.pink.opacity(0.8) : DarkTheme.cardElevated, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button(settings.t("win.refresh")) { audio.refreshAll() }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.55))
                }

                rowDivider

                Text(settings.t("audio.output"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                ForEach(audio.outputDevices) { dev in
                    Button {
                        audio.setDefaultOutput(deviceID: dev.id)
                    } label: {
                        HStack {
                            Image(systemName: dev.id == audio.defaultOutputID ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(dev.id == audio.defaultOutputID ? DarkTheme.activeIcon : .white.opacity(0.4))
                            Text(dev.name)
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }

                if !audio.appChannels.isEmpty {
                    rowDivider
                    HStack {
                        Text(settings.t("audio.mixer"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text("0% – 200%")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.35))
                    }

                    if let tapError = audio.lastTapError {
                        let isSilentError = tapError == settings.t("audio.tap_silent_permission_error")
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DarkTheme.orange)
                                Text(isSilentError ? tapError : "\(settings.t("audio.tap_permission_error")) (\(tapError))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 6) {
                                Button(settings.t("audio.request_audio_privacy")) {
                                    audio.requestAudioCapturePermission()
                                }
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(DarkTheme.orange.opacity(0.25), in: Capsule())
                                .foregroundStyle(DarkTheme.orange)
                                .buttonStyle(.plain)

                                Button(settings.t("audio.open_audio_privacy")) {
                                    audio.openAudioCapturePrivacySettings()
                                }
                                .font(.system(size: 10, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.1), in: Capsule())
                                .foregroundStyle(.white.opacity(0.82))
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                        .background(DarkTheme.cardElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    ForEach(audio.appChannels) { ch in
                        let isBoosted = ch.volume > 1.01
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(ch.isPlayingAudio ? DarkTheme.green : Color.white.opacity(0.22))
                                    .frame(width: 6, height: 6)
                                Text(ch.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                if ch.isPermissionBlocked {
                                    Text("IZIN")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(DarkTheme.orange.opacity(0.22), in: Capsule())
                                        .foregroundStyle(DarkTheme.orange)
                                } else if ch.isTapActive {
                                    Text("TAP")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(DarkTheme.activeIcon.opacity(0.22), in: Capsule())
                                        .foregroundStyle(DarkTheme.activeIcon)
                                }
                                Spacer()
                                if ch.supportsDirectControl {
                                    Button {
                                        audio.setAppVolume(bundleID: ch.id, volume: 1.0)
                                    } label: {
                                        Text("\(Int((ch.volume * 100).rounded()))%")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(ch.isMuted ? DarkTheme.pink : (isBoosted ? DarkTheme.orange : .white.opacity(0.65)))
                                            .frame(width: 34, alignment: .trailing)
                                    }
                                    .buttonStyle(.plain)
                                    .help("100%")
                                    Button {
                                        audio.toggleAppMute(bundleID: ch.id)
                                    } label: {
                                        Image(systemName: ch.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(ch.isMuted ? DarkTheme.pink : .white.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    audio.focusApp(bundleID: ch.id)
                                } label: {
                                    Image(systemName: "arrow.up.forward.app")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                .buttonStyle(.plain)
                                .help(settings.t("audio.focus_app"))
                            }
                            if ch.supportsDirectControl {
                                Slider(
                                    value: Binding(
                                        get: { ch.volume },
                                        set: { audio.setAppVolume(bundleID: ch.id, volume: $0) }
                                    ),
                                    in: 0...2.0
                                )
                                .tint(ch.isMuted ? DarkTheme.pink : (isBoosted ? DarkTheme.orange : DarkTheme.activeIcon))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Windows Card (with Chrome / all-Space windows + Rectangle actions)

    private var windowsCardView: some View {
        VStack(spacing: 10) {
            darkCard {
                VStack(alignment: .leading, spacing: 10) {
                    if !permissions.accessibilityGranted {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(alignment: .top, spacing: 7) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DarkTheme.orange)
                                Text(settings.t("win.ax_missing_banner"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button {
                                permissions.request(.accessibility)
                                permissions.openSystemSettings(for: .accessibility)
                            } label: {
                                Text(settings.t("win.grant_ax"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(DarkTheme.orange.opacity(0.24), in: RoundedRectangle(cornerRadius: 7))
                                    .foregroundStyle(DarkTheme.orange)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(DarkTheme.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DarkTheme.orange.opacity(0.35), lineWidth: 1))
                    }

                    HStack(spacing: 6) {
                        quickPillToggle(title: "⌥⌘", isOn: $settings.windowShortcutsEnabled, needsAX: true)
                        quickPillToggle(title: "⌘Tab", isOn: $settings.windowSwitcherCmdTabEnabled, needsAX: true)
                        quickPillToggle(title: "Dock", isOn: $settings.dockHoverPreviewEnabled, needsAX: true)
                    }

                    rowDivider

                    HStack {
                        Text("\(settings.t("win.switcher")) (\(win.windowItems.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        Spacer()
                        Button(settings.t("win.refresh")) { win.refreshWindows() }
                            .font(.system(size: 10.5))
                            .buttonStyle(.plain)
                            .foregroundStyle(DarkTheme.activeIcon)
                    }

                    if win.windowItems.isEmpty {
                        Text(settings.t("win.no_windows"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.45))
                    } else {
                        ForEach(win.windowItems.prefix(12)) { item in
                            Button {
                                win.focusWindowItem(item)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(nsImage: item.appIcon)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 18, height: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(.white.opacity(0.92))
                                            .lineLimit(1)
                                        Text(item.appName + (item.isMinimized ? " · \(settings.t("win.minimized"))" : ""))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(12)
            }

            darkCard {
                VStack(alignment: .leading, spacing: 6) {
                    rectangleGroup(titleKey: "win.group.halves", actions: [.leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf])
                    rectangleGroup(titleKey: "win.group.quarters", actions: [.topLeft, .topRight, .bottomLeft, .bottomRight])
                    rectangleGroup(titleKey: "win.group.thirds", actions: [.leftThird, .centerThird, .rightThird, .leftTwoThirds, .centerTwoThirds, .rightTwoThirds])
                    rectangleGroup(titleKey: "win.group.size", actions: [.maximize, .almostMaximize, .maximizeHeight, .makeLarger, .makeSmaller, .center, .restore, .nextDisplay, .previousDisplay])
                }
                .padding(12)
            }
        }
    }

    // MARK: - Cleaner Card

    private var cleanerCardView: some View {
        let mem = cleaner.memoryBreakdown
        return darkCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(settings.t("clean.ram_title"), systemImage: "memorychip.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button(settings.t("win.refresh")) { cleaner.refreshMemoryBreakdown() }
                        .font(.system(size: 10.5))
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.55))
                }

                HStack(spacing: 6) {
                    statBadge(label: settings.t("clean.ram_cached"), value: String(format: "%.1f GB", mem.cachedFilesGB), color: DarkTheme.cyan)
                    statBadge(label: settings.t("clean.ram_purgeable"), value: String(format: "%.1f GB", mem.purgeableGB), color: DarkTheme.orange)
                    statBadge(label: settings.t("clean.ram_free"), value: String(format: "%.1f GB", mem.freeGB), color: DarkTheme.green)
                }

                HStack(spacing: 6) {
                    Button {
                        cleaner.flushRAMCache(includeDNS: false)
                    } label: {
                        Text(cleaner.isFlushingRAM ? settings.t("clean.cleaning") : settings.t("clean.ram_flush"))
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(DarkTheme.activeFill, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DarkTheme.activeBorder, lineWidth: 1))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(cleaner.isFlushingRAM)

                    Button {
                        cleaner.flushRAMCache(includeDNS: true)
                    } label: {
                        Text("RAM + DNS")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(DarkTheme.cardElevated, in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                    .disabled(cleaner.isFlushingRAM)
                }

                rowDivider

                HStack {
                    Text(settings.t("clean.disk_title"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button(cleaner.isScanning ? settings.t("clean.scanning") : settings.t("clean.scan")) {
                        cleaner.scanAllCaches()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(DarkTheme.activeIcon)
                    .disabled(cleaner.isScanning || cleaner.isCleaning)
                }

                ForEach(cleaner.categories) { cat in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(get: { cat.isSelected }, set: { cleaner.setCategory(cat.id, selected: $0) }))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        Text(settings.t(cat.id.labelKey))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                        Spacer()
                        Text(CacheCleanerEngine.formatBytes(cat.bytes))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(cat.bytes > 100 * 1024 * 1024 ? DarkTheme.orange : .white.opacity(0.6))
                    }
                }

                Button {
                    cleaner.cleanSelectedCaches()
                } label: {
                    Text(
                        cleaner.isCleaning
                        ? settings.t("clean.cleaning")
                        : "\(settings.t("clean.clean_selected")) (\(CacheCleanerEngine.formatBytes(cleaner.totalSelectedBytes)))"
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(DarkTheme.activeBorder, in: RoundedRectangle(cornerRadius: 9))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(cleaner.isCleaning || cleaner.isScanning)

                if let msg = cleaner.lastResultMessage {
                    Label(msg, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DarkTheme.green)
                }
            }
            .padding(14)
        }
    }

    // MARK: - Tools Card (Clipboard, Capture/OCR, Keep Awake, Shelf)

    private var toolsCardView: some View {
        VStack(spacing: 10) {
            if settings.isModuleEnabled(.capture) || settings.isModuleEnabled(.productivity) {
                darkCard {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            if settings.isModuleEnabled(.capture) {
                                actionTile(settings.t("cap.area"), symbol: "viewfinder", active: false, tint: DarkTheme.activeIcon) {
                                    onDismissPopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        capture.captureArea()
                                    }
                                }
                                actionTile(settings.t("cap.ocr"), symbol: "text.viewfinder", active: false, tint: DarkTheme.cyan) {
                                    onDismissPopover()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        capture.captureOCR()
                                    }
                                }
                            }
                            if settings.isModuleEnabled(.productivity) {
                                actionTile(settings.t("prod.clean_url"), symbol: "link.badge.plus", active: false, tint: DarkTheme.green) { prod.cleanClipboardURLManually() }
                                actionTile(settings.t("prod.paste_plain"), symbol: "text.alignleft", active: false, tint: .purple) { prod.pasteAsPlainText() }
                            }
                        }

                        if settings.isModuleEnabled(.input) {
                            rowDivider
                            HStack(spacing: 6) {
                                Image(systemName: input.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                                    .foregroundStyle(input.isKeepAwakeActive ? DarkTheme.orange : .white.opacity(0.6))
                                Text(settings.t("input.keep_awake"))
                                    .font(.system(size: 12, weight: .medium))
                                Spacer()
                                Button(input.isKeepAwakeActive ? settings.t("app.disabled") : settings.t("timer.start")) {
                                    input.toggleKeepAwake()
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(input.isKeepAwakeActive ? DarkTheme.orange.opacity(0.25) : DarkTheme.cardElevated, in: Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(12)
                }
            }

            if settings.isModuleEnabled(.productivity) {
                darkCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(settings.t("prod.clipboard"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                            Spacer()
                            if !prod.history.isEmpty {
                                Button(settings.t("app.clear")) { prod.clearUnpinned() }
                                    .font(.system(size: 10))
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        if prod.history.isEmpty {
                            Text(settings.t("prod.clipboard_empty"))
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.45))
                        } else {
                            ForEach(prod.history.prefix(8)) { entry in
                                Button {
                                    prod.copyEntry(entry)
                                } label: {
                                    HStack {
                                        Text(entry.preview)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.white.opacity(0.88))
                                            .lineLimit(1)
                                        Spacer()
                                        if entry.isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.system(size: 9))
                                                .foregroundStyle(DarkTheme.orange)
                                        }
                                    }
                                    .padding(.vertical, 3)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    // MARK: - Reusable Dark Card Helpers

    private func darkCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DarkTheme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DarkTheme.border, lineWidth: 1))
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(DarkTheme.divider)
            .frame(height: 1)
    }

    private func infoRow(symbol: String, symbolColor: Color, title: String, subtitle: String?, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13.5))
                .foregroundStyle(symbolColor)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                if let sub = subtitle, !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.48))
                }
            }
            Spacer()
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
    }

    private func statBadge(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
    }

    private func quickPillToggle(title: String, isOn: Binding<Bool>, needsAX: Bool = false) -> some View {
        let dotColor: Color = {
            if !isOn.wrappedValue { return Color.white.opacity(0.25) }
            if needsAX && !permissions.accessibilityGranted { return DarkTheme.orange }
            return DarkTheme.green
        }()
        return Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(isOn.wrappedValue ? DarkTheme.activeFill : DarkTheme.cardElevated, in: Capsule())
            .overlay(Capsule().strokeBorder(isOn.wrappedValue ? DarkTheme.activeBorder : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func rectangleGroup(titleKey: String, actions: [WindowSnapAction]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(settings.t(titleKey))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 3)
            ForEach(actions) { action in
                Button {
                    win.snapFrontmostWindow(action)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: action.symbolName)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(width: 16)
                        Text(settings.t(action.labelKey))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                        Spacer()
                        if !action.shortcutDisplay.isEmpty {
                            Text(action.shortcutDisplay)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func actionTile(_ title: String, symbol: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(active ? .white : tint)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(active ? tint : DarkTheme.cardElevated, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }
}
