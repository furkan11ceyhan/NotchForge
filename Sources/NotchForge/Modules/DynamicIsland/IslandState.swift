import Foundation
import SwiftUI
import Combine

public enum IslandExpansionState: Equatable {
    case idle
    case compact
    case expanded
}

public struct IslandHUDNotification: Identifiable, Equatable {
    public let id = UUID()
    public let symbolName: String
    public let title: String
    public let subtitle: String?
    public let level: Double?
    public let accentColor: Color
    public let duration: TimeInterval

    public init(
        symbolName: String,
        title: String,
        subtitle: String? = nil,
        level: Double? = nil,
        accentColor: Color = .cyan,
        duration: TimeInterval = 2.4
    ) {
        self.symbolName = symbolName
        self.title = title
        self.subtitle = subtitle
        self.level = level
        self.accentColor = accentColor
        self.duration = duration
    }

    public static func == (lhs: IslandHUDNotification, rhs: IslandHUDNotification) -> Bool {
        lhs.id == rhs.id
    }
}

public final class IslandState: ObservableObject {
    public static let shared = IslandState()

    @Published public var expansion: IslandExpansionState = .idle
    @Published public var selectedTab: IslandTab = .media
    @Published public var isPinned: Bool = false
    @Published public var isDragTargeted: Bool = false
    @Published public var activeHUD: IslandHUDNotification?
    @Published public var currentGeometry: NotchGeometry = NotchGeometry.resolve(mode: .builtIn)

    // Focus / Pomodoro timer
    @Published public var timerDurationSeconds: Int = 25 * 60
    @Published public var timerRemainingSeconds: Int = 25 * 60
    @Published public var timerRunning: Bool = false
    @Published public var showTimerSoundControls: Bool = false
    @Published public private(set) var isTimerRinging: Bool = false

    private var hudDismissWorkItem: DispatchWorkItem?
    private var focusTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        TimerSoundPlayer.shared.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing in
                self?.isTimerRinging = playing
            }
            .store(in: &cancellables)
    }

    public func postHUD(_ notification: IslandHUDNotification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.hudDismissWorkItem?.cancel()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                self.activeHUD = notification
                if self.expansion == .idle {
                    self.expansion = .compact
                }
            }

            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    if self.activeHUD?.id == notification.id {
                        self.activeHUD = nil
                        if !self.isPinned && self.expansion == .compact && !self.shouldStayCompact {
                            self.expansion = .idle
                        }
                    }
                }
            }
            self.hudDismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + notification.duration, execute: work)
        }
    }

    public var shouldStayCompact: Bool {
        guard AppSettings.shared.islandShowCompactLiveActivity else { return false }
        return timerRunning || NowPlayingService.shared.isPlaying || AudioModule.shared.isMicMuted
    }

    public var formattedTimer: String {
        let mins = timerRemainingSeconds / 60
        let secs = timerRemainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public func setTimerPreset(minutes: Int) {
        TimerSoundPlayer.shared.stop()
        pauseTimer()
        timerDurationSeconds = max(60, minutes * 60)
        timerRemainingSeconds = timerDurationSeconds
    }

    public func toggleTimer() {
        if timerRunning {
            pauseTimer()
        } else {
            startTimer()
        }
    }

    public func startTimer() {
        TimerSoundPlayer.shared.stop()
        if timerRemainingSeconds <= 0 {
            timerRemainingSeconds = timerDurationSeconds
        }
        timerRunning = true
        if expansion == .idle && AppSettings.shared.islandShowCompactLiveActivity {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                expansion = .compact
            }
        }
        focusTimer?.invalidate()
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.timerRemainingSeconds > 1 {
                self.timerRemainingSeconds -= 1
            } else {
                self.timerRemainingSeconds = 0
                self.pauseTimer()
                let settings = AppSettings.shared
                if settings.timerSoundEnabled {
                    TimerSoundPlayer.shared.play(
                        preset: settings.timerSoundPreset,
                        volume: settings.timerSoundVolume,
                        repeatCount: settings.timerSoundRepeatCount
                    )
                }
                self.postHUD(
                    IslandHUDNotification(
                        symbolName: "bell.badge.fill",
                        title: settings.t("timer.finished"),
                        subtitle: settings.t("timer.title"),
                        accentColor: .orange,
                        duration: 5.0
                    )
                )
            }
        }
    }

    public func stopTimerAlarm() {
        TimerSoundPlayer.shared.stop()
    }

    public func pauseTimer() {
        timerRunning = false
        focusTimer?.invalidate()
        focusTimer = nil
    }

    public func resetTimer() {
        TimerSoundPlayer.shared.stop()
        pauseTimer()
        timerRemainingSeconds = timerDurationSeconds
    }

    public func stopAllTimers() {
        hudDismissWorkItem?.cancel()
        TimerSoundPlayer.shared.stop()
        pauseTimer()
    }
}
