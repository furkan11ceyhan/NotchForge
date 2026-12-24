import SwiftUI

public struct EqualizerBarsView: View {
    public let isAnimating: Bool
    public var color: Color = .cyan
    public var barCount: Int = 4

    public init(isAnimating: Bool, color: Color = .cyan, barCount: Int = 4) {
        self.isAnimating = isAnimating
        self.color = color
        self.barCount = barCount
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !isAnimating)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { index in
                    let wave = isAnimating
                        ? abs(sin(t * 4.5 + Double(index) * 1.1)) * 0.72 + 0.28
                        : 0.22
                    Capsule()
                        .fill(color.gradient)
                        .frame(width: 2.6, height: 14 * wave)
                        .animation(.easeInOut(duration: 0.14), value: wave)
                }
            }
            .frame(height: 16)
        }
    }
}

public struct IslandMediaView: View {
    @ObservedObject var media = NowPlayingService.shared
    @ObservedObject var settings = AppSettings.shared

    public init() {}

    public var body: some View {
        if media.title.isEmpty {
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 48, height: 48)
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(settings.t("island.no_media"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(settings.t("island.media_hint"))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                }

                // Universal media keys always work (browsers, YouTube, etc.)
                transportButtons
                    .padding(.top, 2)
            }
            .padding(.horizontal, 6)
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button {
                        media.openSourceApp()
                    } label: {
                        Group {
                            if let art = media.artwork {
                                Image(nsImage: art)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(LinearGradient(colors: [.purple, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    Image(systemName: "music.note")
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(media.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer()
                            EqualizerBarsView(isAnimating: media.isPlaying, color: .cyan, barCount: 4)
                        }
                        Text(media.artist.isEmpty ? media.sourceApp : media.artist)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                        if !media.sourceApp.isEmpty {
                            Text(media.sourceApp)
                                .font(.system(size: 9.5, weight: .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.1), in: Capsule())
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                }

                // Progress bar
                if media.duration > 0 {
                    VStack(spacing: 3) {
                        GeometryReader { geo in
                            let ratio = max(0, min(1, media.position / media.duration))
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.14))
                                    .frame(height: 3.5)
                                Capsule()
                                    .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(4, geo.size.width * ratio), height: 3.5)
                            }
                        }
                        .frame(height: 4)
                        HStack {
                            Text(formatTime(media.position))
                            Spacer()
                            Text(formatTime(media.duration))
                        }
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                    }
                }

                transportButtons
            }
            .padding(.horizontal, 4)
        }
    }

    private var transportButtons: some View {
        HStack(spacing: 28) {
            Button {
                media.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)

            Button {
                media.playPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: media.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: media.isPlaying ? 0 : 1)
                }
            }
            .buttonStyle(.plain)

            Button {
                media.nextTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
