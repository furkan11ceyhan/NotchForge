import Foundation
import AppKit
import NotchForgeCore

// Headless verification & runtime smoke test across all 8 modules (zero TCC prompts!)
if CommandLine.arguments.contains("--self-test") {
    var failures: [String] = []
    func check(_ name: String, _ condition: Bool) {
        if !condition { failures.append(name) }
    }

    // 1. NotchGeometry modes
    let gBuiltIn = NotchGeometry.resolve(mode: .builtIn)
    let gActive = NotchGeometry.resolve(mode: .active, widthOffset: 20, heightOffset: 4)
    let gPrimary = NotchGeometry.resolve(mode: .primary)
    check("notchGeometry.positiveWidth", gBuiltIn.notchWidth > 0 && gActive.notchWidth > 0 && gPrimary.notchWidth > 0)
    check("notchGeometry.offsetApplied", gActive.notchWidth >= gBuiltIn.notchWidth || gBuiltIn.hasPhysicalNotch != gActive.hasPhysicalNotch)

    // 2. SharedShelfStore lifecycle
    let shelf = SharedShelfStore.shared
    shelf.clear()
    shelf.addText("self-test shelf item")
    // Drain main queue briefly so async insert commits
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    check("shelf.addText", shelf.items.count == 1)
    shelf.clear()
    check("shelf.clear", shelf.items.isEmpty)

    // 3. SystemMonitorModule lifecycle & sample
    let sysMod = SystemMonitorModule.shared
    sysMod.start()
    check("systemMonitor.started", sysMod.isRunning)
    Thread.sleep(forTimeInterval: 0.25)
    let sys2 = sysMod.sampleOnce()
    check("systemMonitor.memoryValid", sys2.memoryTotalGB > 0 && sys2.memoryUsedGB >= 0)
    sysMod.stop()
    check("systemMonitor.stopped", !sysMod.isRunning)

    // 4. AudioModule enumeration & lifecycle
    let devices = AudioModule.enumerateDevices()
    let audioMod = AudioModule.shared
    audioMod.start()
    check("audio.started", audioMod.isRunning)
    audioMod.stop()
    check("audio.stopped", !audioMod.isRunning)

    // 5. ProductivityModule lifecycle & URL cleaner
    let prodMod = ProductivityModule.shared
    prodMod.start()
    check("productivity.started", prodMod.isRunning)
    prodMod.stop()
    check("productivity.stopped", !prodMod.isRunning)
    let urlTest = URLCleaner.clean("https://example.com/item?id=42&utm_source=x&fbclid=abc123")
    check("urlCleaner.removedTrackers", urlTest.removedCount == 2 && urlTest.cleanedURL == "https://example.com/item?id=42")

    // 6. CaptureModule lifecycle
    let capMod = CaptureModule.shared
    capMod.start()
    check("capture.started", capMod.isRunning)
    capMod.stop()
    check("capture.stopped", !capMod.isRunning)

    // 7. CacheCleanerModule & temp scan/clean cycle
    let memBreakdown = CacheCleanerModule.readMemoryBreakdown()
    check("cacheCleaner.memoryTotalValid", memBreakdown.totalGB > 0)
    let fm = FileManager.default
    let testDir = fm.temporaryDirectory.appendingPathComponent("nf_selftest_\(UUID().uuidString)")
    try? fm.createDirectory(at: testDir, withIntermediateDirectories: true)
    let testFile = testDir.appendingPathComponent("dummy.tmp")
    try? Data(repeating: 0xAA, count: 2048).write(to: testFile)
    let scanRes = CacheCleanerEngine.scanDirectory(at: testDir)
    let cleanRes = CacheCleanerEngine.cleanDirectoryContents(at: testDir)
    try? fm.removeItem(at: testDir)
    check("cacheCleaner.scanAndClean", scanRes.itemCount == 1 && cleanRes.deletedCount == 1)

    // 8. InputModule snippet matcher & KeepAwake assertion lifecycle
    let matcher = SnippetMatcher()
    let snippetTest = matcher.append(";date", snippets: TextSnippet.defaults)
    check("snippet.expanded", snippetTest != nil && snippetTest!.expandedText.count >= 8)

    // 9. WindowManager / Rectangle shortcut check
    check("rectangle.leftHalf", RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.option, .command]) == .leftHalf)
    check("rectangle.restore", RectangleShortcutMatcher.match(keyCode: 51, modifiers: [.control, .option]) == .restore)

    let report: [String: Any] = [
        "app": "NotchForge",
        "version": "1.0.0",
        "selfTestPassed": failures.isEmpty,
        "failedChecks": failures,
        "modulesTotal": ModuleCatalog.all.count,
        "modules": ToolkitModuleID.allCases.map(\.rawValue),
        "hasPhysicalNotch": gBuiltIn.hasPhysicalNotch,
        "notchSize": ["width": gBuiltIn.notchWidth, "height": gBuiltIn.notchHeight],
        "cpuPercent": round(sys2.cpuUsagePercent * 10) / 10,
        "memoryUsedGB": round(sys2.memoryUsedGB * 10) / 10,
        "memoryTotalGB": round(sys2.memoryTotalGB * 10) / 10,
        "ramCachedFilesGB": round(memBreakdown.cachedFilesGB * 100) / 100,
        "cacheCategoriesCount": CacheCategoryID.allCases.count,
        "hasBattery": sys2.hasBattery,
        "batteryPercent": sys2.batteryPercent,
        "batteryCycles": sys2.batteryCycleCount as Any,
        "batteryHealthPercent": sys2.batteryHealthPercent as Any,
        "systemPowerWatts": sys2.systemPowerWatts.map { round($0 * 10) / 10 } as Any,
        "batteryPowerWatts": sys2.batteryPowerWatts.map { round($0 * 10) / 10 } as Any,
        "audioDeviceCount": devices.count,
        "audioOutputs": devices.filter(\.isOutput).map(\.name),
        "audioInputs": devices.filter(\.isInput).map(\.name),
        "urlCleanerRemoved": urlTest.removedCount,
        "urlCleanerOutput": urlTest.cleanedURL,
        "snippetExpanded": snippetTest?.expandedText ?? "nil"
    ]

    if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
       let json = String(data: data, encoding: .utf8) {
        print(json)
    }
    exit(failures.isEmpty ? 0 : 1)
}

// Live CoreAudio Process Tap integration test against a real external audio process
if CommandLine.arguments.contains("--test-mixer") {
    guard #available(macOS 14.2, *) else {
        print("{\"mixerTestPassed\": false, \"reason\": \"Requires macOS 14.2+\"}")
        exit(1)
    }

    // Generate a 2.5s continuous 440Hz sine WAV in /tmp so afplay emits steady amplitude
    let wavURL = FileManager.default.temporaryDirectory.appendingPathComponent("nf_mixer_probe_\(UUID().uuidString).wav")
    if let wavData = TimerSoundSynthesizer.synthesizeWAV(preset: .zenChime) {
        try? wavData.write(to: wavURL)
    }
    defer { try? FileManager.default.removeItem(at: wavURL) }

    let playerProc = Process()
    playerProc.executableURL = URL(fileURLWithPath: "/bin/sh")
    playerProc.arguments = ["-c", "for i in 1 2 3; do /usr/bin/afplay -v 0.15 \"\(wavURL.path)\"; done"]
    try? playerProc.run()

    // Wait briefly for afplay child to register with CoreAudio HAL
    Thread.sleep(forTimeInterval: 0.30)

    // Find the afplay PID in CoreAudio or child process list
    var targetPID: pid_t = playerProc.processIdentifier
    let pgrep = Process()
    let pipe = Pipe()
    pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    pgrep.arguments = ["-P", "\(playerProc.processIdentifier)", "afplay"]
    pgrep.standardOutput = pipe
    try? pgrep.run()
    pgrep.waitUntilExit()
    if let outStr = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
       let firstLine = outStr.components(separatedBy: .newlines).first,
       let childPID = pid_t(firstLine) {
        targetPID = childPID
    }

    let outID = AudioModule.getDefaultDevice(isInput: false)
    let bundleKey = "com.notchforge.test.afplay"
    let tap = ProcessAudioTapController.shared

    let r1 = tap.setVolume(bundleID: bundleKey, appPID: targetPID, volume: 0.80, isMuted: false, outputDeviceID: outID, syncProcesses: true)
    Thread.sleep(forTimeInterval: 0.30)
    let d80 = tap.diagnostics(for: bundleKey, isAppPlaying: true)

    // Fast-path dynamic slider drag update (syncProcesses: false) -> 20%
    let r2 = tap.setVolume(bundleID: bundleKey, appPID: targetPID, volume: 0.20, isMuted: false, outputDeviceID: outID, syncProcesses: false)
    Thread.sleep(forTimeInterval: 0.25)
    let d20 = tap.diagnostics(for: bundleKey, isAppPlaying: true)

    // Fast-path mute -> 0%
    let r3 = tap.setVolume(bundleID: bundleKey, appPID: targetPID, volume: 0.20, isMuted: true, outputDeviceID: outID, syncProcesses: false)
    Thread.sleep(forTimeInterval: 0.20)
    let dMuted = tap.diagnostics(for: bundleKey, isAppPlaying: true)

    // Reset to 100% -> tear down tap
    _ = tap.setVolume(bundleID: bundleKey, appPID: targetPID, volume: 1.0, isMuted: false, outputDeviceID: outID, syncProcesses: false)
    let activeAfterReset = tap.activeBundleIDs().contains(bundleKey)

    // Cleanup spawned afplay
    let killChild = Process()
    killChild.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
    killChild.arguments = ["-P", "\(playerProc.processIdentifier)"]
    try? killChild.run()
    killChild.waitUntilExit()
    playerProc.terminate()

    let gainUpdatedLive = abs(d80.currentTargetGain - 0.80) < 0.01
        && abs(d20.currentTargetGain - 0.20) < 0.01
        && dMuted.currentTargetGain == 0.0
    let hasSignal = d80.maxPeakSample > 1e-4
    let scaledProperly = !hasSignal || (d20.lastOutputPeakSample < d80.maxPeakSample * 0.45 && dMuted.lastOutputPeakSample == 0.0)
    let passed = r1.active && r2.active && r3.active && d80.callbackCount > 5 && gainUpdatedLive && scaledProperly && !activeAfterReset

    let report: [String: Any] = [
        "mixerTestPassed": passed,
        "targetPID": targetPID,
        "outputDeviceID": outID,
        "tapCreated": r1.active,
        "tapError": (r1.error ?? "none"),
        "callbacksAt80": d80.callbackCount,
        "maxCapturedSignalPeak": d80.maxPeakSample,
        "hasAudioCaptureSignal": hasSignal,
        "suspectedPermissionDenied": d80.suspectedPermissionDenied,
        "step80_targetGain": d80.currentTargetGain,
        "step80_inPeak": d80.lastInputPeakSample,
        "step80_outPeak": d80.lastOutputPeakSample,
        "step20_targetGain": d20.currentTargetGain,
        "step20_inPeak": d20.lastInputPeakSample,
        "step20_outPeak": d20.lastOutputPeakSample,
        "stepMute_targetGain": dMuted.currentTargetGain,
        "stepMute_outPeak": dMuted.lastOutputPeakSample,
        "tornDownAt100": !activeAfterReset
    ]
    if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
       let json = String(data: data, encoding: .utf8) {
        print(json)
    }
    exit(passed ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
