import SwiftUI

public struct IslandQuickControlsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var state = IslandState.shared
    @ObservedObject var sys = SystemMonitorModule.shared
    @ObservedObject var audio = AudioModule.shared
    @ObservedObject var input = InputModule.shared
    @ObservedObject var prod = ProductivityModule.shared
    @ObservedObject var capture = CaptureModule.shared
    @ObservedObject var cleaner = CacheCleanerModule.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 9) {
            // Live mini gauges row (only if System Monitor is enabled)
            if settings.isModuleEnabled(.systemMonitor) {
                HStack(spacing: 8) {
                    miniGauge(label: "CPU", value: "\(Int(sys.snapshot.cpuUsagePercent))%", ratio: sys.snapshot.cpuUsagePercent / 100, color: .cyan)
                    miniGauge(label: "RAM", value: "\(Int(sys.snapshot.memoryUsedPercent))%", ratio: sys.snapshot.memoryUsedPercent / 100, color: .purple)
                    miniGauge(
                        label: settings.t("sys.battery"),
                        value: sys.snapshot.hasBattery ? "\(sys.snapshot.batteryPercent)%" : "AC",
                        ratio: sys.snapshot.hasBattery ? Double(sys.snapshot.batteryPercent) / 100 : 1,
                        color: sys.snapshot.isCharging ? .green : (sys.snapshot.batteryPercent < 20 ? .red : .mint)
                    )
                }
            }

            // Quick toggles
            HStack(spacing: 7) {
                if settings.isModuleEnabled(.audio) {
                    quickButton(
                        title: audio.isMicMuted ? settings.t("audio.mic_muted") : settings.t("audio.mic_mute"),
                        symbol: audio.isMicMuted ? "mic.slash.fill" : "mic.fill",
                        isActive: audio.isMicMuted,
                        tint: .red
                    ) {
                        audio.toggleMicMute()
                    }
                }

                if settings.isModuleEnabled(.input) {
                    quickButton(
                        title: settings.t("input.keep_awake"),
                        symbol: input.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                        isActive: input.isKeepAwakeActive,
                        tint: .orange
                    ) {
                        input.toggleKeepAwake()
                    }
                }

                if settings.isModuleEnabled(.productivity) {
                    quickButton(
                        title: settings.t("prod.clean_url"),
                        symbol: "link.badge.plus",
                        isActive: false,
                        tint: .cyan
                    ) {
                        prod.cleanClipboardURLManually()
                    }
                }

                if settings.isModuleEnabled(.capture) {
                    quickButton(
                        title: "OCR",
                        symbol: "text.viewfinder",
                        isActive: false,
                        tint: .blue
                    ) {
                        state.expansion = .idle
                        capture.captureOCR()
                    }
                }

                if settings.isModuleEnabled(.cacheCleaner) {
                    quickButton(
                        title: cleaner.isCleaning ? "..." : settings.t("clean.quick_btn"),
                        symbol: "sparkles",
                        isActive: cleaner.isCleaning,
                        tint: .mint
                    ) {
                        cleaner.cleanSelectedCaches()
                    }
                }
            }

            // Focus / Pomodoro timer bar
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(state.timerRunning ? .orange : .white.opacity(0.65))

                Text(state.formattedTimer)
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)

                HStack(spacing: 4) {
                    ForEach([5, 15, 25], id: \.self) { mins in
                        Button("\(mins)m") {
                            state.setTimerPreset(minutes: mins)
                        }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                Button {
                    state.toggleTimer()
                } label: {
                    Image(systemName: state.timerRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(state.timerRunning ? Color.orange : Color.cyan.opacity(0.8), in: Circle())
                }
                .buttonStyle(.plain)

                Button {
                    state.resetTimer()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func miniGauge(label: String, value: String, ratio: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: max(3, geo.size.width * max(0, min(1, ratio))))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func quickButton(title: String, symbol: String, isActive: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isActive ? .white : tint)
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(isActive ? 1.0 : 0.78))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? tint.opacity(0.75) : Color.white.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
    }
}
