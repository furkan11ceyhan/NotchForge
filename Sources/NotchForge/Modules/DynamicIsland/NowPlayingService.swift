import Foundation
import AppKit
import Combine
import CoreAudio
import NotchForgeCore

public final class NowPlayingService: ObservableObject {
    public static let shared = NowPlayingService()

    @Published public private(set) var title: String = ""
    @Published public private(set) var artist: String = ""
    @Published public private(set) var album: String = ""
    @Published public private(set) var sourceApp: String = ""
    @Published public private(set) var sourceBundleID: String = ""
    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var artwork: NSImage?
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var position: Double = 0

    private var timer: Timer?
    private let workQueue = DispatchQueue(label: "com.notchforge.nowplaying", qos: .utility)
    private var lastArtworkURL: String = ""
    private var cachedArtwork: NSImage?

    private static let browserDescriptors: [(bundleID: String, appName: String, isSafari: Bool)] = [
        ("com.google.Chrome", "Google Chrome", false),
        ("com.brave.Browser", "Brave Browser", false),
        ("company.thebrowser.Browser", "Arc", false),
        ("com.microsoft.edgemac", "Microsoft Edge", false),
        ("com.apple.Safari", "Safari", true),
        ("org.mozilla.firefox", "Firefox", false)
    ]

    private init() {}

    public func start() {
        stop()
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func poll() {
        workQueue.async { [weak self] in
            guard let self = self else { return }
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let activeAudioBundles = Self.activeAudioOutputBrowserBundles()

            // 1. Actively playing Spotify or Apple Music takes top priority.
            var pausedNative: TrackSnapshot?
            if running.contains("com.spotify.client"), let info = self.querySpotify() {
                if info.isPlaying {
                    self.apply(info)
                    return
                }
                pausedNative = info
            }
            if running.contains("com.apple.Music"), let info = self.queryAppleMusic() {
                if info.isPlaying {
                    self.apply(info)
                    return
                }
                if pausedNative == nil { pausedNative = info }
            }

            // 2. Check running browsers for active audio output or open video/media tabs (Chrome, Safari, Brave, Arc, Edge, Firefox).
            if let browserSnap = self.queryRunningBrowsers(running: running, activeAudioBundles: activeAudioBundles) {
                self.apply(browserSnap)
                return
            }

            // 3. Fallback to paused native player metadata if available.
            if let paused = pausedNative {
                self.apply(paused)
                return
            }

            self.clearNowPlaying()
        }
    }

    private func clearNowPlaying() {
        lastArtworkURL = ""
        cachedArtwork = nil
        DispatchQueue.main.async {
            if self.isPlaying || !self.title.isEmpty || !self.sourceApp.isEmpty {
                self.title = ""
                self.artist = ""
                self.album = ""
                self.sourceApp = ""
                self.sourceBundleID = ""
                self.isPlaying = false
                self.artwork = nil
                self.duration = 0
                self.position = 0
            }
        }
    }

    public func playPause() {
        sendMediaKey(keyType: 16) // NX_KEYTYPE_PLAY
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.poll()
        }
    }

    public func nextTrack() {
        sendMediaKey(keyType: 17) // NX_KEYTYPE_NEXT
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.poll()
        }
    }

    public func previousTrack() {
        sendMediaKey(keyType: 18) // NX_KEYTYPE_PREVIOUS
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.poll()
        }
    }

    public func openSourceApp() {
        let targetBundle: String? = {
            if !sourceBundleID.isEmpty { return sourceBundleID }
            if sourceApp == "Spotify" { return "com.spotify.client" }
            if sourceApp == "Music" { return "com.apple.Music" }
            if sourceApp.contains("Chrome") { return "com.google.Chrome" }
            if sourceApp.contains("Safari") { return "com.apple.Safari" }
            if sourceApp.contains("Brave") { return "com.brave.Browser" }
            if sourceApp.contains("Arc") { return "company.thebrowser.Browser" }
            if sourceApp.contains("Edge") { return "com.microsoft.edgemac" }
            if sourceApp.contains("Firefox") { return "org.mozilla.firefox" }
            return nil
        }()
        guard let id = targetBundle,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private struct TrackSnapshot {
        let title: String
        let artist: String
        let album: String
        let sourceApp: String
        let sourceBundleID: String
        let isPlaying: Bool
        let duration: Double
        let position: Double
        let artworkURL: String
    }

    private func fetchArtwork(from url: URL) -> NSImage? {
        let sem = DispatchSemaphore(value: 0)
        var fetched: NSImage?
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 3.0)
        let task = URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data = data, let img = NSImage(data: data) {
                fetched = img
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 3.5)
        return fetched
    }

    private func apply(_ snapshot: TrackSnapshot) {
        if snapshot.artworkURL != lastArtworkURL {
            lastArtworkURL = snapshot.artworkURL
            if let url = URL(string: snapshot.artworkURL), snapshot.artworkURL.hasPrefix("http") {
                cachedArtwork = fetchArtwork(from: url)
            } else {
                cachedArtwork = nil
            }
        }

        let resolvedIcon = cachedArtwork ?? defaultAppIcon(forBundleID: snapshot.sourceBundleID)

        DispatchQueue.main.async {
            self.title = snapshot.title
            self.artist = snapshot.artist
            self.album = snapshot.album
            self.sourceApp = snapshot.sourceApp
            self.sourceBundleID = snapshot.sourceBundleID
            self.isPlaying = snapshot.isPlaying
            self.duration = snapshot.duration
            self.position = snapshot.position
            self.artwork = resolvedIcon
        }
    }

    private func defaultAppIcon(forBundleID bundleID: String) -> NSImage? {
        if !bundleID.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
    }

    // MARK: - CoreAudio Active Audio Output Browser Detection

    private static func activeAudioOutputBrowserBundles() -> Set<String> {
        guard #available(macOS 14.2, *) else { return [] }

        var listAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size) == noErr,
              size > 0
        else { return [] }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &listAddr, 0, nil, &size, &objects) == noErr else {
            return []
        }

        var result = Set<String>()
        for obj in objects {
            var runningOut: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            var runAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(obj, &runAddr, 0, nil, &runSize, &runningOut) == noErr,
                  runningOut != 0
            else { continue }

            // Check bundle ID first (covers Chrome Helper, WebKit GPU, etc.)
            var bundleStr = ""
            var bid: CFString = "" as CFString
            var bidSize = UInt32(MemoryLayout<CFString>.size)
            var bidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if withUnsafeMutablePointer(to: &bid, { ptr in
                AudioObjectGetPropertyData(obj, &bidAddr, 0, nil, &bidSize, ptr)
            }) == noErr {
                bundleStr = (bid as String).lowercased()
            }

            if let mapped = mapHelperBundleToBrowser(bundleStr) {
                result.insert(mapped)
                continue
            }

            // Fallback: inspect PID executable name via NSRunningApplication / proc_name.
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pidSize, &pid) == noErr && pid > 0 {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    let b = (app.bundleIdentifier ?? "").lowercased()
                    let n = (app.localizedName ?? "").lowercased()
                    if let mapped = mapHelperBundleToBrowser(b) ?? mapProcessNameToBrowser(n) {
                        result.insert(mapped)
                    }
                }
            }
        }
        return result
    }

    private static func mapHelperBundleToBrowser(_ lower: String) -> String? {
        if lower.hasPrefix("com.google.chrome") { return "com.google.Chrome" }
        if lower.hasPrefix("com.brave.browser") { return "com.brave.Browser" }
        if lower.hasPrefix("company.thebrowser.browser") { return "company.thebrowser.Browser" }
        if lower.hasPrefix("com.microsoft.edgemac") { return "com.microsoft.edgemac" }
        if lower.hasPrefix("com.apple.safari") || lower.hasPrefix("com.apple.webkit") { return "com.apple.Safari" }
        if lower.hasPrefix("org.mozilla.firefox") { return "org.mozilla.firefox" }
        return nil
    }

    private static func mapProcessNameToBrowser(_ lower: String) -> String? {
        if lower.contains("chrome") { return "com.google.Chrome" }
        if lower.contains("brave") { return "com.brave.Browser" }
        if lower.contains("arc") { return "company.thebrowser.Browser" }
        if lower.contains("edge") { return "com.microsoft.edgemac" }
        if lower.contains("safari") || lower.contains("webkit") { return "com.apple.Safari" }
        if lower.contains("firefox") { return "org.mozilla.firefox" }
        return nil
    }

    // MARK: - Browser Media Tab Polling

    private func queryRunningBrowsers(running: Set<String>, activeAudioBundles: Set<String>) -> TrackSnapshot? {
        // First prioritize browsers actively outputting audio!
        let ordered = Self.browserDescriptors.sorted { lhs, rhs in
            let lAct = activeAudioBundles.contains(lhs.bundleID)
            let rAct = activeAudioBundles.contains(rhs.bundleID)
            if lAct != rAct { return lAct }
            return false
        }

        for browser in ordered where running.contains(browser.bundleID) {
            let isOutputtingAudio = activeAudioBundles.contains(browser.bundleID)
            let isFirefox = browser.bundleID == "org.mozilla.firefox"

            if isFirefox {
                if isOutputtingAudio {
                    return TrackSnapshot(
                        title: browser.appName,
                        artist: AppSettings.shared.t("media.playing_in_browser"),
                        album: "",
                        sourceApp: browser.appName,
                        sourceBundleID: browser.bundleID,
                        isPlaying: true,
                        duration: 0,
                        position: 0,
                        artworkURL: ""
                    )
                }
                continue
            }

            let tabs = fetchBrowserTabList(appName: browser.appName, isSafari: browser.isSafari)
            if let best = selectBestMediaTab(from: tabs, browserIsOutputtingAudio: isOutputtingAudio) {
                let parsed = MediaTitleParser.parseBrowserTab(title: best.title, url: best.url, browserName: browser.appName)
                return TrackSnapshot(
                    title: parsed.title,
                    artist: parsed.subtitle,
                    album: "",
                    sourceApp: browser.appName,
                    sourceBundleID: browser.bundleID,
                    isPlaying: isOutputtingAudio,
                    duration: 0,
                    position: 0,
                    artworkURL: parsed.artworkURL ?? ""
                )
            }

            // Even if AppleScript / Automation permission is unavailable, still reflect active Chrome audio!
            if isOutputtingAudio {
                return TrackSnapshot(
                    title: browser.appName,
                    artist: AppSettings.shared.t("media.playing_in_browser"),
                    album: "",
                    sourceApp: browser.appName,
                    sourceBundleID: browser.bundleID,
                    isPlaying: true,
                    duration: 0,
                    position: 0,
                    artworkURL: ""
                )
            }
        }
        return nil
    }

    private struct SimpleTab {
        let title: String
        let url: String
        let isActive: Bool
    }

    private func selectBestMediaTab(from tabs: [SimpleTab], browserIsOutputtingAudio: Bool) -> SimpleTab? {
        guard !tabs.isEmpty else { return nil }
        // 1. Active tab that is a media site (YouTube, Twitch, Netflix, etc.)
        if let activeMedia = tabs.first(where: { $0.isActive && MediaTitleParser.isMediaURL($0.url) }) {
            return activeMedia
        }
        // 2. Background tab that is a media site when browser is actively playing audio
        if browserIsOutputtingAudio, let bgMedia = tabs.first(where: { MediaTitleParser.isMediaURL($0.url) }) {
            return bgMedia
        }
        // 3. Browser is outputting audio on an unknown media site (e.g. Twitter/Instagram/course video)
        if browserIsOutputtingAudio, let active = tabs.first(where: { $0.isActive && !$0.title.isEmpty }) {
            return active
        }
        // 4. Open paused media tab so the user can press Play directly from the Dynamic Island
        if let pausedMedia = tabs.first(where: { MediaTitleParser.isMediaURL($0.url) }) {
            return pausedMedia
        }
        return nil
    }

    private func fetchBrowserTabList(appName: String, isSafari: Bool) -> [SimpleTab] {
        let scriptSource: String
        if isSafari {
            scriptSource = """
            tell application "Safari"
                set outText to ""
                set wCount to 0
                repeat with w in windows
                    set wCount to wCount + 1
                    if wCount > 3 then exit repeat
                    set curTab to index of current tab of w
                    set tIdx to 1
                    repeat with t in tabs of w
                        set tName to ""
                        set tURL to ""
                        try
                            set tName to name of t
                            set tURL to URL of t
                        end try
                        set isAct to (tIdx = curTab)
                        set outText to outText & isAct & "|||" & tName & "|||" & tURL & linefeed
                        set tIdx to tIdx + 1
                        if tIdx > 20 then exit repeat
                    end repeat
                end repeat
                return outText
            end tell
            """
        } else {
            scriptSource = """
            tell application "\(appName)"
                set outText to ""
                set wCount to 0
                repeat with w in windows
                    set wCount to wCount + 1
                    if wCount > 3 then exit repeat
                    set curTab to active tab index of w
                    set tIdx to 1
                    repeat with t in tabs of w
                        set tName to ""
                        set tURL to ""
                        try
                            set tName to title of t
                            set tURL to URL of t
                        end try
                        set isAct to (tIdx = curTab)
                        set outText to outText & isAct & "|||" & tName & "|||" & tURL & linefeed
                        set tIdx to tIdx + 1
                        if tIdx > 20 then exit repeat
                    end repeat
                end repeat
                return outText
            end tell
            """
        }

        guard let raw = runAppleScript(scriptSource), !raw.isEmpty else { return [] }
        var tabs: [SimpleTab] = []
        for line in raw.components(separatedBy: .newlines) {
            let parts = line.components(separatedBy: "|||")
            guard parts.count >= 3 else { continue }
            let isActive = parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "true"
            let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let url = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
            tabs.append(SimpleTab(title: title, url: url, isActive: isActive))
        }
        return tabs
    }

    // MARK: - Native Music & Spotify Polling

    private func querySpotify() -> TrackSnapshot? {
        let script = """
        tell application "Spotify"
            set pState to player state as string
            if pState is "playing" or pState is "paused" then
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to (duration of current track) / 1000
                set tPos to player position
                set tArt to artwork url of current track
                return pState & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & (tDur as string) & "|||" & (tPos as string) & "|||" & tArt
            end if
        end tell
        """
        return parseSnapshot(from: runAppleScript(script), sourceApp: "Spotify", bundleID: "com.spotify.client")
    }

    private func queryAppleMusic() -> TrackSnapshot? {
        let script = """
        tell application "Music"
            set pState to player state as string
            if pState is "playing" or pState is "paused" then
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to duration of current track
                set tPos to player position
                return pState & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & (tDur as string) & "|||" & (tPos as string) & "|||"
            end if
        end tell
        """
        return parseSnapshot(from: runAppleScript(script), sourceApp: "Music", bundleID: "com.apple.Music")
    }

    private func parseSnapshot(from output: String?, sourceApp: String, bundleID: String) -> TrackSnapshot? {
        guard let output = output, !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 6 else { return nil }
        let isPlaying = parts[0].trimmingCharacters(in: .whitespacesAndNewlines) == "playing"
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = parts[2]
        let album = parts[3]
        let dur = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let pos = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        let artURL = parts.count >= 7 ? parts[6].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return TrackSnapshot(
            title: title,
            artist: artist,
            album: album,
            sourceApp: sourceApp,
            sourceBundleID: bundleID,
            isPlaying: isPlaying,
            duration: dur,
            position: pos,
            artworkURL: artURL
        )
    }

    private func runAppleScript(_ source: String) -> String? {
        var error: NSDictionary?
        guard let appleScript = NSAppleScript(source: source) else { return nil }
        let result = appleScript.executeAndReturnError(&error)
        guard error == nil else { return nil }
        return result.stringValue
    }

    private func sendMediaKey(keyType: Int32) {
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | ((down ? 0xa : 0xb) << 8))
            guard let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) else { return }
            ev.cgEvent?.post(tap: .cghidEventTap)
        }
        post(down: true)
        post(down: false)
    }
}
