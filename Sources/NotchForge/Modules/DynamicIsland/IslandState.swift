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

    private var hudDismissWorkItem: DispatchWorkItem?
    private var focusTimer: Timer?

    private init() {}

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
                NSSound(named: "Glass")?.play()
                self.postHUD(
                    IslandHUDNotification(
                        symbolName: "timer",
                        title: AppSettings.shared.t("timer.finished"),
                        subtitle: AppSettings.shared.t("timer.title"),
                        accentColor: .orange,
                        duration: 4.0
                    )
                )
            }
        }
    }

    public func pauseTimer() {
        timerRunning = false
        focusTimer?.invalidate()
        focusTimer = nil
    }

    public func resetTimer() {
        pauseTimer()
        timerRemainingSeconds = timerDurationSeconds
    }

    public func stopAllTimers() {
        hudDismissWorkItem?.cancel()
        pauseTimer()
    }
}
