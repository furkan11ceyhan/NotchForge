import Foundation
import AppKit
import CoreAudio
import AudioToolbox
import Combine
import SwiftUI
import NotchForgeCore

public struct AudioDeviceInfo: Identifiable, Equatable {
    public let id: AudioDeviceID
    public let name: String
    public let isInput: Bool
    public let isOutput: Bool
}

public struct AppAudioChannel: Identifiable, Equatable {
    public let id: String // bundle identifier
    public let name: String
    public let pid: pid_t
    public var volume: Double // 0.0 ... 2.0
    public var isMuted: Bool
    public let supportsDirectControl: Bool
    public let isPlayingAudio: Bool
    public let isTapActive: Bool
}

public final class AudioModule: ObservableObject, ToolkitModule {
    public static let shared = AudioModule()

    public let id: ToolkitModuleID = .audio
    @Published public private(set) var isRunning: Bool = false

    @Published public private(set) var outputDevices: [AudioDeviceInfo] = []
    @Published public private(set) var inputDevices: [AudioDeviceInfo] = []
    @Published public private(set) var defaultOutputID: AudioDeviceID = 0
    @Published public private(set) var defaultInputID: AudioDeviceID = 0
    @Published public var masterVolume: Double = 0.5
    @Published public private(set) var isMicMuted: Bool = false
    @Published public var appChannels: [AppAudioChannel] = []
    @Published public private(set) var lastTapError: String? = nil

    private var desiredVolumes: [String: Double] = [:]
    private var desiredMutes: [String: Bool] = [:]
    private var lastKnownOutputID: AudioDeviceID = 0
    private var workspaceObserver: NSObjectProtocol?
    private var refreshTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshAll()
        startAppleMusicBlocker()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            self?.refreshAll()
        }
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        if #available(macOS 14.2, *) {
            ProcessAudioTapController.shared.destroyAll()
        }
        cancellables.removeAll()
    }

    public func refreshAll() {
        let devices = Self.enumerateDevices()
        let outID = Self.getDefaultDevice(isInput: false)
        let inID = Self.getDefaultDevice(isInput: true)
        let vol = Double(Self.getOutputVolume(deviceID: outID))
        let muted = Self.getInputMuted(deviceID: inID)

        if #available(macOS 14.2, *) {
            if lastKnownOutputID != 0 && lastKnownOutputID != outID {
                ProcessAudioTapController.shared.handleDefaultOutputChanged(newDeviceID: outID)
            }
            lastKnownOutputID = outID

            let runningApps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.bundleIdentifier != nil
            }
            let runningByBundle = Dictionary(
                runningApps.compactMap { app in
                    app.bundleIdentifier.map { ($0, app.processIdentifier) }
                },
                uniquingKeysWith: { first, _ in first }
            )
            let runningBundleIDs = Set(runningByBundle.keys)
            for activeID in ProcessAudioTapController.shared.activeBundleIDs() where !runningBundleIDs.contains(activeID) {
                ProcessAudioTapController.shared.destroyTap(bundleID: activeID)
            }

            // Re-sync taps for running apps with non-default desired gain or mute
            var syncError: String? = nil
            var syncedAny = false
            for (bundleID, pid) in runningByBundle {
                let targetVol = AudioGainMath.clampVolume(desiredVolumes[bundleID] ?? 1.0)
                let targetMute = desiredMutes[bundleID] ?? false
                let isAppleScriptApp = bundleID == "com.apple.Music" || bundleID == "com.spotify.client"
                let needsTap = isAppleScriptApp
                    ? (!targetMute && targetVol > 1.0)
                    : AudioGainMath.needsProcessTap(volume: targetVol, isMuted: targetMute)
                if needsTap {
                    let res = ProcessAudioTapController.shared.setVolume(
                        bundleID: bundleID,
                        appPID: pid,
                        volume: targetVol,
                        isMuted: targetMute,
                        outputDeviceID: outID
                    )
                    syncedAny = true
                    if let err = res.error {
                        syncError = err
                    }
                }
            }
            if syncedAny {
                DispatchQueue.main.async {
                    self.lastTapError = syncError
                }
            }
        } else {
            lastKnownOutputID = outID
        }

        let channels = buildAppChannels()

        DispatchQueue.main.async {
            self.outputDevices = devices.filter(\.isOutput)
            self.inputDevices = devices.filter(\.isInput)
            self.defaultOutputID = outID
            self.defaultInputID = inID
            self.masterVolume = vol
            self.isMicMuted = muted
            self.appChannels = channels
        }
    }

    public func setDefaultOutput(deviceID: AudioDeviceID) {
        Self.setDefaultDevice(deviceID: deviceID, isInput: false)
        refreshAll()
        if let dev = outputDevices.first(where: { $0.id == deviceID }), AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "speaker.wave.2.fill",
                    title: dev.name,
                    subtitle: AppSettings.shared.t("audio.output"),
                    accentColor: .cyan,
                    duration: 2.2
                )
            )
        }
    }

    public func setDefaultInput(deviceID: AudioDeviceID) {
        Self.setDefaultDevice(deviceID: deviceID, isInput: true)
        refreshAll()
        if let dev = inputDevices.first(where: { $0.id == deviceID }), AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "mic.fill",
                    title: dev.name,
                    subtitle: AppSettings.shared.t("audio.input"),
                    accentColor: .green,
                    duration: 2.2
                )
            )
        }
    }

    public func setMasterVolume(_ value: Double) {
        let clamped = max(0, min(1, value))
        masterVolume = clamped
        Self.setOutputVolume(Float32(clamped), deviceID: defaultOutputID)
    }

    public func toggleMicMute() {
        let next = !isMicMuted
        Self.setInputMuted(next, deviceID: defaultInputID)
        isMicMuted = next
        if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            let s = AppSettings.shared
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: next ? "mic.slash.fill" : "mic.fill",
                    title: next ? s.t("audio.mic_muted") : s.t("audio.mic_live"),
                    accentColor: next ? .red : .green,
                    duration: 2.0
                )
            )
        }
    }

    public func setAppVolume(bundleID: String, volume: Double) {
        let clamped = AudioGainMath.clampVolume(volume)
        let nextMute = clamped > 0.01 ? false : (desiredMutes[bundleID] ?? false)
        desiredVolumes[bundleID] = clamped
        desiredMutes[bundleID] = nextMute

        var pid: pid_t = 0
        if let idx = appChannels.firstIndex(where: { $0.id == bundleID }) {
            pid = appChannels[idx].pid
            let ch = appChannels[idx]
            appChannels[idx] = AppAudioChannel(
                id: ch.id,
                name: ch.name,
                pid: ch.pid,
                volume: clamped,
                isMuted: nextMute,
                supportsDirectControl: ch.supportsDirectControl,
                isPlayingAudio: ch.isPlayingAudio,
                isTapActive: ch.isTapActive
            )
        } else if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            pid = running.processIdentifier
        }

        applyAppAudioControl(bundleID: bundleID, pid: pid, volume: clamped, isMuted: nextMute)
    }

    public func toggleAppMute(bundleID: String) {
        guard let idx = appChannels.firstIndex(where: { $0.id == bundleID }) else { return }
        let ch = appChannels[idx]
        let nextMute = !ch.isMuted
        let vol = AudioGainMath.clampVolume(desiredVolumes[bundleID] ?? ch.volume)
        desiredMutes[bundleID] = nextMute
        desiredVolumes[bundleID] = vol

        appChannels[idx] = AppAudioChannel(
            id: ch.id,
            name: ch.name,
            pid: ch.pid,
            volume: vol,
            isMuted: nextMute,
            supportsDirectControl: ch.supportsDirectControl,
            isPlayingAudio: ch.isPlayingAudio,
            isTapActive: ch.isTapActive
        )

        applyAppAudioControl(bundleID: bundleID, pid: ch.pid, volume: vol, isMuted: nextMute)
    }

    public func openAudioCapturePrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public func focusApp(bundleID: String) {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else { return }
        app.unhide()
        app.activate(options: [.activateAllWindows])
    }

    private func applyAppAudioControl(bundleID: String, pid: pid_t, volume: Double, isMuted: Bool) {
        let clamped = AudioGainMath.clampVolume(volume)
        let isAppleScriptApp = bundleID == "com.apple.Music" || bundleID == "com.spotify.client"

        if isAppleScriptApp {
            if !isMuted && clamped > 1.0 {
                applyAppleScriptVolume(bundleID: bundleID, percent: 100)
                if #available(macOS 14.2, *) {
                    let res = ProcessAudioTapController.shared.setVolume(
                        bundleID: bundleID,
                        appPID: pid,
                        volume: clamped,
                        isMuted: false,
                        outputDeviceID: defaultOutputID
                    )
                    updateTapStatus(bundleID: bundleID, active: res.active, error: res.error)
                }
            } else {
                if #available(macOS 14.2, *) {
                    ProcessAudioTapController.shared.destroyTap(bundleID: bundleID)
                    updateTapStatus(bundleID: bundleID, active: false, error: nil)
                }
                let targetPercent = isMuted ? 0 : Int((clamped * 100).rounded())
                applyAppleScriptVolume(bundleID: bundleID, percent: targetPercent)
            }
            return
        }

        if #available(macOS 14.2, *) {
            let res = ProcessAudioTapController.shared.setVolume(
                bundleID: bundleID,
                appPID: pid,
                volume: clamped,
                isMuted: isMuted,
                outputDeviceID: defaultOutputID
            )
            updateTapStatus(bundleID: bundleID, active: res.active, error: res.error)
        }
    }

    private func updateTapStatus(bundleID: String, active: Bool, error: String?) {
        DispatchQueue.main.async {
            if let error = error {
                self.lastTapError = error
            } else if active || !AudioGainMath.needsProcessTap(volume: self.desiredVolumes[bundleID] ?? 1.0, isMuted: self.desiredMutes[bundleID] ?? false) {
                self.lastTapError = nil
            }
            if let idx = self.appChannels.firstIndex(where: { $0.id == bundleID }) {
                let ch = self.appChannels[idx]
                if ch.isTapActive != active {
                    self.appChannels[idx] = AppAudioChannel(
                        id: ch.id,
                        name: ch.name,
                        pid: ch.pid,
                        volume: ch.volume,
                        isMuted: ch.isMuted,
                        supportsDirectControl: ch.supportsDirectControl,
                        isPlayingAudio: ch.isPlayingAudio,
                        isTapActive: active
                    )
                }
            }
        }
    }

    private func applyAppleScriptVolume(bundleID: String, percent: Int) {
        let clampedPercent = max(0, min(100, percent))
        let script: String?
        if bundleID == "com.apple.Music" {
            script = "tell application \"Music\" to set sound volume to \(clampedPercent)"
        } else if bundleID == "com.spotify.client" {
            script = "tell application \"Spotify\" to set sound volume to \(clampedPercent)"
        } else {
            script = nil
        }
        guard let source = script else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&err)
        }
    }

    private func buildAppChannels() -> [AppAudioChannel] {
        let knownDirect: Set<String> = ["com.apple.Music", "com.spotify.client"]
        let commonAudioApps: Set<String> = [
            "com.apple.Music", "com.spotify.client", "com.apple.Safari",
            "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac",
            "company.thebrowser.Browser", "org.mozilla.firefox",
            "org.videolan.vlc", "com.colliderli.iina",
            "com.microsoft.VSCode", "com.hnc.Discord", "us.zoom.xos", "com.microsoft.teams2"
        ]

        var activePIDs = Set<pid_t>()
        var activeBundles = Set<String>()
        var activeTapIDs = Set<String>()
        let hasProcessTap: Bool
        if #available(macOS 14.2, *) {
            hasProcessTap = true
            let info = Self.readActiveAudioProcesses()
            activePIDs = info.pids
            activeBundles = info.bundleIDs
            activeTapIDs = ProcessAudioTapController.shared.activeBundleIDs()
        } else {
            hasProcessTap = false
        }

        let existing = Dictionary(uniqueKeysWithValues: appChannels.map { ($0.id, $0) })
        var result: [AppAudioChannel] = []
        var seen = Set<String>()

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  !seen.contains(bundleID)
            else { continue }

            let lower = bundleID.lowercased()
            let isPlaying = activePIDs.contains(app.processIdentifier) ||
                activeBundles.contains(where: { $0 == lower || $0.hasPrefix(lower + ".") }) ||
                (lower == "com.apple.safari" && activeBundles.contains(where: { $0.hasPrefix("com.apple.webkit") }))
            let isKnown = commonAudioApps.contains(bundleID)
            let isTapped = activeTapIDs.contains(bundleID)
            guard isPlaying || isKnown || isTapped else { continue }

            seen.insert(bundleID)
            let prev = existing[bundleID]
            let isDirect = hasProcessTap || knownDirect.contains(bundleID)
            let initialVol = AudioGainMath.clampVolume(desiredVolumes[bundleID] ?? prev?.volume ?? 1.0)
            let initialMute = desiredMutes[bundleID] ?? prev?.isMuted ?? false
            result.append(
                AppAudioChannel(
                    id: bundleID,
                    name: app.localizedName ?? bundleID,
                    pid: app.processIdentifier,
                    volume: initialVol,
                    isMuted: initialMute,
                    supportsDirectControl: isDirect,
                    isPlayingAudio: isPlaying,
                    isTapActive: isTapped
                )
            )
        }

        return result.sorted {
            if $0.isPlayingAudio != $1.isPlayingAudio { return $0.isPlayingAudio }
            if $0.isTapActive != $1.isTapActive { return $0.isTapActive }
            if $0.supportsDirectControl != $1.supportsDirectControl {
                return $0.supportsDirectControl
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    @available(macOS 14.2, *)
    private static func readActiveAudioProcesses() -> (pids: Set<pid_t>, bundleIDs: Set<String>) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0
        else { return ([], []) }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var list = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &list) == noErr else {
            return ([], [])
        }

        var pids = Set<pid_t>()
        var bundles = Set<String>()
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var bidAddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for obj in list {
            var isRunningOut: UInt32 = 0
            var runSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(obj, &runAddr, 0, nil, &runSize, &isRunningOut) == noErr,
                  isRunningOut != 0
            else { continue }

            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            if AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pidSize, &pid) == noErr && pid > 0 {
                pids.insert(pid)
            }

            var bid: CFString = "" as CFString
            var bidSize = UInt32(MemoryLayout<CFString>.size)
            if withUnsafeMutablePointer(to: &bid, { ptr in
                AudioObjectGetPropertyData(obj, &bidAddr, 0, nil, &bidSize, ptr)
            }) == noErr {
                let s = (bid as String).lowercased()
                if !s.isEmpty {
                    bundles.insert(s)
                    if s.hasPrefix("com.apple.webkit") {
                        bundles.insert("com.apple.safari")
                    }
                }
            }
        }
        return (pids, bundles)
    }

    private func startAppleMusicBlocker() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard AppSettings.shared.blockAppleMusicAutoLaunch,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.apple.Music"
            else { return }

            app.terminate()
            if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                IslandState.shared.postHUD(
                    IslandHUDNotification(
                        symbolName: "hand.raised.fill",
                        title: AppSettings.shared.t("audio.blocked_toast"),
                        subtitle: "Apple Music",
                        accentColor: .orange,
                        duration: 2.5
                    )
                )
            }
        }
    }

    // MARK: - CoreAudio Helpers

    public static func enumerateDevices() -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0
        else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else {
            return []
        }

        return ids.compactMap { devID in
            let name = deviceName(for: devID) ?? "Audio Device \(devID)"
            let hasIn = streamChannelCount(for: devID, scope: kAudioDevicePropertyScopeInput) > 0
            let hasOut = streamChannelCount(for: devID, scope: kAudioDevicePropertyScopeOutput) > 0
            guard hasIn || hasOut else { return nil }
            return AudioDeviceInfo(id: devID, name: name, isInput: hasIn, isOutput: hasOut)
        }
    }

    private static func deviceName(for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        return status == noErr ? (name as String) : nil
    }

    private static func streamChannelCount(for deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
            return 0
        }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let bufferList = raw.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    public static func getDefaultDevice(isInput: Bool) -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devID)
        return devID
    }

    private static func setDefaultDevice(deviceID: AudioDeviceID, isInput: Bool) {
        var address = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, size, &id)
    }

    private static func getOutputVolume(deviceID: AudioDeviceID) -> Float32 {
        guard deviceID != 0 else { return 0.5 }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var volume: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr {
            return volume
        }
        return 0.5
    }

    private static func setOutputVolume(_ volume: Float32, deviceID: AudioDeviceID) {
        guard deviceID != 0 else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var vol = volume
        let size = UInt32(MemoryLayout<Float32>.size)
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &vol)
    }

    private static func getInputMuted(deviceID: AudioDeviceID) -> Bool {
        guard deviceID != 0 else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var vol: Float32 = 1.0
        var volSize = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &volSize, &vol) == noErr {
            return vol < 0.01
        }
        return false
    }

    private static func setInputMuted(_ muted: Bool, deviceID: AudioDeviceID) {
        guard deviceID != 0 else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var val: UInt32 = muted ? 1 : 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &val)
            return
        }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var vol: Float32 = muted ? 0.0 : 1.0
        let size = UInt32(MemoryLayout<Float32>.size)
        AudioObjectSetPropertyData(deviceID, &volAddr, 0, nil, size, &vol)
    }
}
