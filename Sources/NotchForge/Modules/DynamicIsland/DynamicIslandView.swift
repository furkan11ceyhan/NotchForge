import SwiftUI

public struct DynamicIslandView: View {
    @ObservedObject var state = IslandState.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var media = NowPlayingService.shared
    @ObservedObject var audio = AudioModule.shared

    public var onOpenSettings: () -> Void

    public init(onOpenSettings: @escaping () -> Void) {
        self.onOpenSettings = onOpenSettings
    }

    private var geom: NotchGeometry { state.currentGeometry }

    private var islandWidth: CGFloat {
        switch state.expansion {
        case .idle:
            return geom.notchWidth
        case .compact:
            if state.activeHUD != nil {
                return max(geom.notchWidth + 160, 348)
            }
            return geom.notchWidth + 116
        case .expanded:
            return 496
        }
    }

    private var islandHeight: CGFloat {
        switch state.expansion {
        case .idle:
            return geom.notchHeight
        case .compact:
            if state.activeHUD != nil {
                return geom.hasPhysicalNotch ? (geom.notchHeight + 52) : 54
            }
            return geom.notchHeight + 6
        case .expanded:
            return 222
        }
    }

    private var shape: NotchShape {
        if geom.hasPhysicalNotch {
            switch state.expansion {
            case .idle:
                return NotchShape(topCornerRadius: 8, bottomCornerRadius: 12)
            case .compact:
                if state.activeHUD != nil {
                    return NotchShape(topCornerRadius: 12, bottomCornerRadius: 20)
                }
                return NotchShape(topCornerRadius: 10, bottomCornerRadius: 15)
            case .expanded:
                return NotchShape(topCornerRadius: 14, bottomCornerRadius: 24)
            }
        } else {
            return NotchShape(topCornerRadius: 0, bottomCornerRadius: state.expansion == .expanded ? 22 : 16)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if geom.hasPhysicalNotch {
                    islandSurface
                        .clipShape(shape)
                        .opacity(state.expansion == .idle ? 0 : 1)
                        .shadow(
                            color: .black.opacity(state.expansion == .expanded ? 0.55 : (state.expansion == .compact ? 0.25 : 0)),
                            radius: state.expansion == .expanded ? 22 : (state.expansion == .compact ? 6 : 0),
                            y: state.expansion == .expanded ? 10 : (state.expansion == .compact ? 2 : 0)
                        )
                } else {
                    islandSurface
                        .clipShape(RoundedRectangle(cornerRadius: state.expansion == .expanded ? 22 : 17, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: state.expansion == .expanded ? 22 : 17, style: .continuous)
                                .strokeBorder(Color.white.opacity(state.expansion == .idle ? 0.08 : 0.14), lineWidth: 1)
                        )
                        .padding(.top, geom.topInset)
                        .shadow(
                            color: .black.opacity(state.expansion == .expanded ? 0.52 : 0.28),
                            radius: state.expansion == .expanded ? 20 : 8,
                            y: state.expansion == .expanded ? 8 : 3
                        )
                }
            }
            .frame(width: islandWidth, height: islandHeight + (geom.hasPhysicalNotch ? 0 : geom.topInset))
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: state.expansion)
            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: state.activeHUD)
            .onTapGesture {
                if state.expansion != .expanded {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        state.expansion = .expanded
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var islandSurface: some View {
        ZStack {
            // Pure obsidian background matching physical MacBook notch hardware
            Color.black

            // Subtle ambient top rim sheen when expanded
            if state.expansion == .expanded {
                LinearGradient(
                    colors: [Color.white.opacity(0.08), Color.clear, Color.cyan.opacity(0.04)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            switch state.expansion {
            case .idle:
                idleContent
            case .compact:
                compactContent
            case .expanded:
                expandedContent
            }
        }
        .frame(width: islandWidth, height: islandHeight)
    }

    private var idleContent: some View {
        HStack {
            if !geom.hasPhysicalNotch {
                HStack(spacing: 6) {
                    Circle()
                        .fill(state.shouldStayCompact ? Color.cyan : Color.white.opacity(0.28))
                        .frame(width: 6, height: 6)
                    Text("NotchForge")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
    }

    @ViewBuilder
    private var compactContent: some View {
        if let hud = state.activeHUD {
            VStack(spacing: 0) {
                if geom.hasPhysicalNotch {
                    // Keep notification content completely below the physical camera housing
                    Color.clear.frame(height: geom.notchHeight + 2)
                }
                HStack(spacing: 10) {
                    Image(systemName: hud.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(hud.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hud.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let sub = hud.subtitle {
                            Text(sub)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if let level = hud.level {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.18))
                                Capsule()
                                    .fill(hud.accentColor)
                                    .frame(width: max(3, geo.size.width * max(0, min(1, level))))
                            }
                        }
                        .frame(width: 64, height: 5)
                    } else if state.isTimerRinging {
                        Button {
                            state.stopTimerAlarm()
                        } label: {
                            Image(systemName: "bell.slash.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Color.orange, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            // Left & right Live Activity wings flanking the notch
            HStack {
                // Left wing
                HStack(spacing: 5) {
                    if media.isPlaying {
                        if let art = media.artwork {
                            Image(nsImage: art)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 18, height: 18)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        } else {
                            Image(systemName: "music.note")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.cyan)
                        }
                    } else if audio.isMicMuted {
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.red)
                    } else if state.timerRunning {
                        Image(systemName: "timer")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.leading, 18)

                Spacer()

                // Right wing
                HStack(spacing: 5) {
                    if state.timerRunning {
                        Text(state.formattedTimer)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.orange)
                    } else if media.isPlaying {
                        EqualizerBarsView(isAnimating: true, color: .cyan, barCount: 3)
                    } else if audio.isMicMuted {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                    }
                }
                .padding(.trailing, 18)
            }
        }
    }

    private var expandedContent: some View {
        let tabs = settings.islandEnabledTabs.isEmpty ? IslandTab.allCases : settings.islandEnabledTabs
        let activeTab = tabs.contains(state.selectedTab) ? state.selectedTab : tabs[0]

        return VStack(spacing: 10) {
            // Header with tab bar & action buttons
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(tabs) { tab in
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                state.selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tab.symbolName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(settings.t(tab.labelKey))
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(activeTab == tab ? .white : .white.opacity(0.6))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                activeTab == tab ? Color.white.opacity(0.16) : Color.clear,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                Button {
                    state.isPinned.toggle()
                } label: {
                    Image(systemName: state.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                        .foregroundStyle(state.isPinned ? .cyan : .white.opacity(0.6))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help(state.isPinned ? settings.t("island.unpin") : settings.t("island.pin"))

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help(settings.t("app.settings"))
            }
            .padding(.top, geom.hasPhysicalNotch ? 26 : 12)

            // Active tab body
            Group {
                switch activeTab {
                case .media:
                    IslandMediaView()
                case .shelf:
                    IslandShelfView()
                case .controls:
                    IslandQuickControlsView()
                case .mirror:
                    IslandMirrorView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 26)
    }
}
