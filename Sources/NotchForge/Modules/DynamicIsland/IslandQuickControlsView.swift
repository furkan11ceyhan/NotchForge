import SwiftUI
import NotchForgeCore

public struct IslandQuickControlsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var state = IslandState.shared
    @ObservedObject var soundPlayer = TimerSoundPlayer.shared
    @ObservedObject var sys = SystemMonitorModule.shared
    @ObservedObject var audio = AudioModule.shared
    @ObservedObject var input = InputModule.shared
    @ObservedObject var prod = ProductivityModule.shared
    @ObservedObject var capture = CaptureModule.shared
    @ObservedObject var cleaner = CacheCleanerModule.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 9) {
            if state.showTimerSoundControls {
                timerSoundPanel
            } else {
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

                if state.isTimerRinging {
                    Button {
                        state.stopTimerAlarm()
                    } label: {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.orange, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(settings.t("timer.sound_stop"))
                }

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        state.showTimerSoundControls.toggle()
                    }
                } label: {
                    Image(systemName: settings.timerSoundEnabled ? "bell.fill" : "bell.slash.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(
                            state.showTimerSoundControls
                                ? .cyan
                                : (settings.timerSoundEnabled ? .orange.opacity(0.9) : .white.opacity(0.45))
                        )
                        .frame(width: 22, height: 22)
                        .background(
                            state.showTimerSoundControls ? Color.cyan.opacity(0.22) : Color.white.opacity(0.1),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .help(settings.t("timer.sound_settings"))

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

    private var timerSoundPanel: some View {
        VStack(spacing: 8) {
            // Header row: title, on/off pill, preview/stop, close
            HStack(spacing: 7) {
                Image(systemName: settings.timerSoundEnabled ? "bell.badge.fill" : "bell.slash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(settings.timerSoundEnabled ? .orange : .white.opacity(0.45))

                Text(settings.t("timer.sound_settings"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))

                Spacer()

                Button {
                    settings.timerSoundEnabled.toggle()
                } label: {
                    Text(settings.timerSoundEnabled ? settings.t("app.enabled") : settings.t("app.disabled"))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(settings.timerSoundEnabled ? .black : .white.opacity(0.7))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            settings.timerSoundEnabled ? Color.orange : Color.white.opacity(0.12),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)

                Button {
                    if soundPlayer.isPlaying {
                        soundPlayer.stop()
                    } else {
                        soundPlayer.playPreview(preset: settings.timerSoundPreset, volume: settings.timerSoundVolume)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: soundPlayer.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(soundPlayer.isPlaying ? settings.t("timer.sound_stop") : settings.t("timer.sound_preview"))
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(soundPlayer.isPlaying ? Color.red.opacity(0.75) : Color.cyan.opacity(0.32), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        state.showTimerSoundControls = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 20, height: 20)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Preset selector row (< Name >)
            HStack(spacing: 8) {
                Button {
                    cyclePreset(step: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)

                Text(settings.t(settings.timerSoundPreset.labelKey))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)

                Button {
                    cyclePreset(step: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Volume slider + repeat count row
            HStack(spacing: 8) {
                Image(systemName: settings.timerSoundVolume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(settings.timerSoundEnabled ? .white.opacity(0.75) : .white.opacity(0.35))
                    .frame(width: 14)

                Slider(value: $settings.timerSoundVolume, in: 0...1.0)
                    .tint(settings.timerSoundEnabled ? .orange : .gray)
                    .disabled(!settings.timerSoundEnabled)

                Text("\(Int((settings.timerSoundVolume * 100).rounded()))%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 32, alignment: .trailing)

                HStack(spacing: 3) {
                    ForEach([1, 2, 3], id: \.self) { count in
                        let selected = settings.timerSoundRepeatCount == count
                        Button("\(count)x") {
                            settings.timerSoundRepeatCount = count
                        }
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(selected ? .black : .white.opacity(0.75))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(selected ? Color.orange : Color.white.opacity(0.1), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func cyclePreset(step: Int) {
        let all = TimerSoundPreset.allCases
        guard let idx = all.firstIndex(of: settings.timerSoundPreset) else { return }
        let nextIdx = (idx + step + all.count) % all.count
        let next = all[nextIdx]
        settings.timerSoundPreset = next
        if settings.timerSoundEnabled {
            soundPlayer.playPreview(preset: next, volume: settings.timerSoundVolume)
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
