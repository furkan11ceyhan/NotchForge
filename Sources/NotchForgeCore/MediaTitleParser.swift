import Foundation

public struct ParsedBrowserMedia: Equatable {
    public let title: String
    public let subtitle: String
    public let artworkURL: String?
    public let isMediaSite: Bool

    public init(title: String, subtitle: String, artworkURL: String?, isMediaSite: Bool) {
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.isMediaSite = isMediaSite
    }
}

public enum MediaTitleParser {
    private static let mediaHosts: [String] = [
        "youtube.com", "youtu.be", "music.youtube.com",
        "twitch.tv", "netflix.com", "open.spotify.com",
        "soundcloud.com", "vimeo.com", "disneyplus.com",
        "primevideo.com", "kick.com", "dailymotion.com",
        "tv.apple.com", "music.apple.com"
    ]

    private static let trailingSuffixes: [String] = [
        " - YouTube Music",
        " - YouTube",
        " - Twitch",
        " - Netflix",
        " - Spotify",
        " - SoundCloud",
        " - Vimeo",
        " - Kick",
        " - Disney+",
        " - Dailymotion",
        " - Google Chrome",
        " — Mozilla Firefox",
        " - Brave",
        " - Microsoft Edge",
        " - Safari"
    ]

    public static func isMediaURL(_ rawURL: String) -> Bool {
        guard let url = URL(string: rawURL),
              let host = url.host?.lowercased()
        else { return false }

        if host == "youtu.be" {
            return url.path.count > 1
        }
        if host.contains("youtube.com") {
            let p = url.path.lowercased()
            if p.hasPrefix("/watch") || p.hasPrefix("/shorts/") || p.hasPrefix("/live/") {
                return true
            }
            if host == "music.youtube.com" {
                return true
            }
            return false
        }
        return mediaHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    public static func extractYouTubeVideoID(from rawURL: String) -> String? {
        guard let components = URLComponents(string: rawURL),
              let host = components.host?.lowercased()
        else { return nil }

        let candidate: String?
        if host == "youtu.be" {
            let trimmed = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            candidate = trimmed.components(separatedBy: "/").first
        } else if host.contains("youtube.com") {
            let path = components.path
            if path.hasPrefix("/shorts/") {
                candidate = String(path.dropFirst("/shorts/".count)).components(separatedBy: "/").first
            } else if path.hasPrefix("/live/") {
                candidate = String(path.dropFirst("/live/".count)).components(separatedBy: "/").first
            } else {
                candidate = components.queryItems?.first(where: { $0.name == "v" })?.value
            }
        } else {
            candidate = nil
        }

        guard let id = candidate, id.count == 11 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard id.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return id
    }

    public static func cleanTabTitle(_ rawTitle: String, host: String? = nil) -> String {
        var title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip leading unread notification badge like "(3) " or "(12) "
        if title.hasPrefix("("), let closeIdx = title.firstIndex(of: ")") {
            let inside = title[title.index(after: title.startIndex)..<closeIdx]
            if !inside.isEmpty && inside.allSatisfy(\.isNumber) {
                let after = title.index(after: closeIdx)
                title = String(title[after...]).trimmingCharacters(in: .whitespaces)
            }
        }

        // Strip trailing known media/browser suffixes
        for suffix in trailingSuffixes {
            if title.hasSuffix(suffix) {
                title = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        if title.isEmpty, let host = host, !host.isEmpty {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return title
    }

    public static func parseBrowserTab(title: String, url: String, browserName: String) -> ParsedBrowserMedia {
        let parsedURL = URL(string: url)
        let host = parsedURL?.host?.lowercased()
        let isMedia = isMediaURL(url)
        let cleanTitle = cleanTabTitle(title, host: host)

        var artworkURL: String? = nil
        if let ytID = extractYouTubeVideoID(from: url) {
            artworkURL = "https://i.ytimg.com/vi/\(ytID)/hqdefault.jpg"
        }

        let subtitle: String
        if let host = host, !host.isEmpty {
            let cleanHost = host.replacingOccurrences(of: "www.", with: "")
            if cleanHost.contains("youtube.com") || cleanHost == "youtu.be" {
                subtitle = cleanHost == "music.youtube.com" ? "YouTube Music · \(browserName)" : "YouTube · \(browserName)"
            } else if cleanHost.contains("twitch.tv") {
                subtitle = "Twitch · \(browserName)"
            } else if cleanHost.contains("netflix.com") {
                subtitle = "Netflix · \(browserName)"
            } else if cleanHost.contains("spotify.com") {
                subtitle = "Spotify Web · \(browserName)"
            } else {
                subtitle = "\(cleanHost) · \(browserName)"
            }
        } else {
            subtitle = browserName
        }

        return ParsedBrowserMedia(
            title: cleanTitle.isEmpty ? browserName : cleanTitle,
            subtitle: subtitle,
            artworkURL: artworkURL,
            isMediaSite: isMedia
        )
    }
}

public enum BatteryTelemetryMath {
    /// Converts AppleSmartBattery raw Temperature (hundredths of °C) to degrees Celsius.
    public static func celsius(fromSmartBatteryRaw raw: Int) -> Double? {
        guard raw > 0 else { return nil }
        let c = Double(raw) / 100.0
        guard c >= 0 && c <= 90 else { return nil }
        return c
    }

    /// Computes power in Watts from voltage (mV) and amperage (mA).
    public static func watts(voltageMV: Int, amperageMA: Int) -> Double? {
        guard voltageMV > 0 else { return nil }
        let w = abs(Double(voltageMV) * Double(amperageMA)) / 1_000_000.0
        guard w >= 0 && w <= 250 else { return nil }
        return w
    }

    public static func formatWatts(_ watts: Double, lang: AppLanguage) -> String {
        let formatted = String(format: "%.1f", max(0, watts))
        let localized = lang == .tr ? formatted.replacingOccurrences(of: ".", with: ",") : formatted
        return "\(localized) W"
    }

    public static func formatRemainingTime(minutes: Int) -> String {
        let clamped = max(0, minutes)
        let hours = clamped / 60
        let mins = clamped % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }
}
