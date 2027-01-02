import Testing
import Foundation
import CoreGraphics
@testable import NotchForgeCore

@Suite("NotchForgeCore Unit Tests")
struct NotchForgeCoreTests {
    // MARK: - URLCleaner
    @Test("URLCleaner strips tracking parameters and preserves real ones")
    func urlCleanerStripsTrackingAndPreservesRealParams() {
        let input = "https://example.com/product?id=42&utm_source=newsletter&utm_medium=email&fbclid=xyz123&gclid=abc&page=2#details"
        let res = URLCleaner.clean(input)
        #expect(res.removedCount == 4)
        #expect(res.cleanedURL.contains("id=42"))
        #expect(res.cleanedURL.contains("page=2"))
        #expect(res.cleanedURL.contains("#details"))
        #expect(!res.cleanedURL.contains("utm_"))
        #expect(!res.cleanedURL.contains("fbclid"))
        #expect(!res.cleanedURL.contains("gclid"))
    }

    @Test("URLCleaner preserves YouTube timestamp")
    func urlCleanerPreservesYouTubeTimestamp() {
        let input = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s&si=tracktoken"
        let res = URLCleaner.clean(input)
        #expect(res.removedCount == 1)
        #expect(res.cleanedURL.contains("v=dQw4w9WgXcQ"))
        #expect(res.cleanedURL.contains("t=42s"))
        #expect(!res.cleanedURL.contains("si="))
    }

    @Test("URLCleaner ignores plain text")
    func urlCleanerIgnoresPlainText() {
        let res = URLCleaner.clean("Merhaba dünya, bu bir link değil")
        #expect(res.removedCount == 0)
        #expect(res.cleanedURL == "Merhaba dünya, bu bir link değil")
    }

    @Test("URLCleaner removes query string when only trackers exist")
    func urlCleanerStripsAllQueryWhenOnlyTrackers() {
        let res = URLCleaner.clean("https://site.com/article?utm_campaign=launch&igshid=999")
        #expect(res.removedCount == 2)
        #expect(res.cleanedURL == "https://site.com/article")
    }

    // MARK: - SnippetMatcher
    @Test("SnippetMatcher expands ISO date and shrug")
    func snippetMatcherExpandsDateAndISO() {
        let fixed = Date(timeIntervalSince1970: 1_766_582_400) // 2025-12-24 13:20:00 UTC
        let matcher = SnippetMatcher()
        let m1 = matcher.append("hello ;iso", snippets: TextSnippet.defaults, now: fixed)
        #expect(m1 != nil)
        #expect(m1?.deleteCount == 4)
        #expect(m1?.expandedText == "2025-12-24")

        let m2 = matcher.append(";shrug", snippets: TextSnippet.defaults, now: fixed)
        #expect(m2?.expandedText == "¯\\_(ツ)_/¯")
    }

    @Test("SnippetMatcher handles backspace properly")
    func snippetMatcherHandlesBackspace() {
        let matcher = SnippetMatcher()
        #expect(matcher.append(";dax", snippets: TextSnippet.defaults) == nil)
        matcher.backspace()
        let match = matcher.append("te", snippets: TextSnippet.defaults)
        #expect(match != nil)
        #expect(match?.snippet.trigger == ";date")
    }

    @Test("SnippetMatcher skips disabled snippets")
    func snippetMatcherRespectsDisabledFlag() {
        let matcher = SnippetMatcher()
        let snippets = [TextSnippet(trigger: ";off", replacement: "nope", enabled: false)]
        #expect(matcher.append(";off", snippets: snippets) == nil)
    }

    // MARK: - WindowSnapCalculator
    @Test("WindowSnapCalculator computes halves and AX conversion")
    func windowSnapHalvesAndAXConversion() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let left = WindowSnapCalculator.appKitFrame(for: .leftHalf, in: visible)
        let right = WindowSnapCalculator.appKitFrame(for: .rightHalf, in: visible)
        #expect(left == CGRect(x: 0, y: 0, width: 720, height: 875))
        #expect(right == CGRect(x: 720, y: 0, width: 720, height: 875))

        let axTop = WindowSnapCalculator.axSnapFrame(for: .topHalf, visibleFrame: visible, primaryScreenHeight: 900)
        #expect(abs(axTop.origin.y - 25) < 0.5)
        #expect(abs(axTop.width - 1440) < 0.5)
    }

    @Test("WindowSnapCalculator detects edge snap zones")
    func edgeSnapDetection() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(WindowSnapCalculator.edgeSnapAction(for: CGPoint(x: 2, y: 450), in: screen) == .leftHalf)
        #expect(WindowSnapCalculator.edgeSnapAction(for: CGPoint(x: 1438, y: 450), in: screen) == .rightHalf)
        #expect(WindowSnapCalculator.edgeSnapAction(for: CGPoint(x: 720, y: 896), in: screen) == .maximize)
        #expect(WindowSnapCalculator.edgeSnapAction(for: CGPoint(x: 720, y: 450), in: screen) == nil)
    }

    @Test("RectangleShortcutMatcher maps all 16 Rectangle shortcuts exactly")
    func rectangleShortcutsMatchExact() {
        // Halves & Maximize & Center
        #expect(RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.option, .command]) == .leftHalf)
        #expect(RectangleShortcutMatcher.match(keyCode: 124, modifiers: [.option, .command]) == .rightHalf)
        #expect(RectangleShortcutMatcher.match(keyCode: 126, modifiers: [.option, .command]) == .topHalf)
        #expect(RectangleShortcutMatcher.match(keyCode: 125, modifiers: [.option, .command]) == .bottomHalf)
        #expect(RectangleShortcutMatcher.match(keyCode: 3, modifiers: [.option, .command]) == .maximize)
        #expect(RectangleShortcutMatcher.match(keyCode: 8, modifiers: [.option, .command]) == .center)
        // Quarters
        #expect(RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.control, .command]) == .topLeft)
        #expect(RectangleShortcutMatcher.match(keyCode: 124, modifiers: [.control, .command]) == .topRight)
        #expect(RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.control, .shift, .command]) == .bottomLeft)
        #expect(RectangleShortcutMatcher.match(keyCode: 124, modifiers: [.control, .shift, .command]) == .bottomRight)
        // Sizing & Restore
        #expect(RectangleShortcutMatcher.match(keyCode: 126, modifiers: [.control, .option, .shift]) == .maximizeHeight)
        #expect(RectangleShortcutMatcher.match(keyCode: 124, modifiers: [.control, .option, .shift]) == .makeLarger)
        #expect(RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.control, .option, .shift]) == .makeSmaller)
        #expect(RectangleShortcutMatcher.match(keyCode: 51, modifiers: [.control, .option]) == .restore)
        // Displays
        #expect(RectangleShortcutMatcher.match(keyCode: 124, modifiers: [.control, .option, .command]) == .nextDisplay)
        #expect(RectangleShortcutMatcher.match(keyCode: 123, modifiers: [.control, .option, .command]) == .previousDisplay)
        // Unmapped combo
        #expect(RectangleShortcutMatcher.match(keyCode: 0, modifiers: [.option, .command]) == nil)
    }

    @Test("WindowSnapCalculator handles Rectangle sizing and multi-display geometry")
    func rectangleSizingAndMultiDisplay() {
        let visible = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let centerHalf = WindowSnapCalculator.appKitFrame(for: .centerHalf, in: visible)
        #expect(centerHalf == CGRect(x: 300, y: 0, width: 600, height: 800))

        let centerTwoThirds = WindowSnapCalculator.appKitFrame(for: .centerTwoThirds, in: visible)
        #expect(centerTwoThirds == CGRect(x: 200, y: 0, width: 800, height: 800))

        let almost = WindowSnapCalculator.appKitFrame(for: .almostMaximize, in: visible)
        #expect(almost.width == 1080)
        #expect(almost.height == 720)

        let cur = CGRect(x: 100, y: 100, width: 500, height: 400)
        let maxH = WindowSnapCalculator.appKitFrame(for: .maximizeHeight, in: visible, currentFrame: cur)
        #expect(maxH == CGRect(x: 100, y: 0, width: 500, height: 800))

        let larger = WindowSnapCalculator.appKitFrame(for: .makeLarger, in: visible, currentFrame: cur)
        #expect(larger.width > cur.width && larger.height > cur.height)

        let smaller = WindowSnapCalculator.appKitFrame(for: .makeSmaller, in: visible, currentFrame: cur)
        #expect(smaller.width < cur.width && smaller.height < cur.height)

        let centered = WindowSnapCalculator.appKitFrame(for: .center, in: visible, currentFrame: cur)
        #expect(centered.size == cur.size)
        #expect(centered.midX == visible.midX && centered.midY == visible.midY)

        let display2 = CGRect(x: 1200, y: 0, width: 1800, height: 1000)
        let moved = WindowSnapCalculator.moveFrameBetweenDisplays(currentFrame: CGRect(x: 0, y: 0, width: 600, height: 800), fromVisible: visible, toVisible: display2)
        #expect(moved == CGRect(x: 1200, y: 0, width: 900, height: 1000))
    }

    // MARK: - ClipboardFilter
    @Test("ClipboardFilter skips concealed password entries")
    func clipboardFilterSkipsConcealedPasswords() {
        #expect(ClipboardFilter.shouldIgnore(pasteboardTypes: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        #expect(!ClipboardFilter.shouldIgnore(pasteboardTypes: ["public.utf8-plain-text"]))
    }

    @Test("ClipboardFilter deduplicates and preserves pin")
    func clipboardFilterDeduplicatesAndPreservesPin() {
        let first = ClipboardEntry(content: "pinned-note", kind: .text, timestamp: Date(timeIntervalSince1970: 10), isPinned: true)
        let second = ClipboardEntry(content: "other", kind: .text, timestamp: Date(timeIntervalSince1970: 20))
        let duplicate = ClipboardEntry(content: "pinned-note", kind: .text, timestamp: Date(timeIntervalSince1970: 30))

        var history = ClipboardFilter.insert(first, into: [], limit: 5)
        history = ClipboardFilter.insert(second, into: history, limit: 5)
        history = ClipboardFilter.insert(duplicate, into: history, limit: 5)

        #expect(history.count == 2)
        #expect(history[0].content == "pinned-note")
        #expect(history[0].isPinned)
    }

    // MARK: - CacheCleanerEngine
    @Test("CacheCleanerEngine blocks symlink escape attacks")
    func cacheCleanerBlocksSymlinkEscape() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("nf_symlink_test_\(UUID().uuidString)")
        let cacheRoot = base.appendingPathComponent("Caches")
        let outsideDir = base.appendingPathComponent("Outside")
        try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let secret = outsideDir.appendingPathComponent("important.txt")
        try Data("do-not-delete".utf8).write(to: secret)

        let symlink = cacheRoot.appendingPathComponent("evil_link")
        try fm.createSymbolicLink(at: symlink, withDestinationURL: secret)

        #expect(!CacheCleanerEngine.isSafeToDelete(url: symlink, insideRoot: cacheRoot))
        let res = CacheCleanerEngine.cleanDirectoryContents(at: cacheRoot)
        #expect(res.deletedCount == 0)
        #expect(res.skippedCount == 1)
        #expect(fm.fileExists(atPath: secret.path))
    }

    @Test("CacheCleanerEngine sums nested directories and respects excludeNames")
    func cacheCleanerNestedAndExcludes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("nf_nested_test_\(UUID().uuidString)")
        let nested = root.appendingPathComponent("appA/sub")
        let excluded = root.appendingPathComponent("Google")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try fm.createDirectory(at: excluded, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data(repeating: 0x11, count: 8192).write(to: nested.appendingPathComponent("chunk.bin"))
        try Data(repeating: 0x22, count: 4096).write(to: excluded.appendingPathComponent("chrome.bin"))

        let scan = CacheCleanerEngine.scanDirectory(at: root, excludeNames: ["Google"])
        #expect(scan.itemCount == 1)
        #expect(scan.bytes >= 8192)

        let clean = CacheCleanerEngine.cleanDirectoryContents(at: root, excludeNames: ["Google"])
        #expect(clean.deletedCount == 1)
        #expect(fm.fileExists(atPath: excluded.appendingPathComponent("chrome.bin").path))
    }

    @Test("WindowSnapCalculator handles all actions, round-trip AX conversion, and negative-origin screens")
    func windowSnapAllActionsAndRoundTrip() {
        let negativeDisplay = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        for action in WindowSnapAction.allCases {
            let rect = WindowSnapCalculator.appKitFrame(for: action, in: negativeDisplay, currentFrame: CGRect(x: -1400, y: 200, width: 600, height: 500))
            #expect(rect.width > 0 && rect.height > 0)
            let ax = WindowSnapCalculator.axFrame(fromAppKit: rect, primaryScreenHeight: 1080)
            let roundTrip = WindowSnapCalculator.appKitFrame(fromAX: ax, primaryScreenHeight: 1080)
            #expect(abs(roundTrip.origin.x - rect.origin.x) < 0.01)
            #expect(abs(roundTrip.origin.y - rect.origin.y) < 0.01)
            #expect(abs(roundTrip.width - rect.width) < 0.01)
            #expect(abs(roundTrip.height - rect.height) < 0.01)
        }
    }

    @Test("URLCleaner ignores non-HTTP schemes and strips marketing prefixes")
    func urlCleanerEdgeCases() {
        #expect(URLCleaner.clean("mailto:test@example.com?utm_source=x").removedCount == 0)
        #expect(URLCleaner.clean("file:///tmp/test.txt?fbclid=1").removedCount == 0)
        let res = URLCleaner.clean("https://example.com/post?pk_campaign=a&mtm_source=b#section")
        #expect(res.removedCount == 2)
        #expect(res.cleanedURL == "https://example.com/post#section")
    }

    @Test("SnippetMatcher handles buffer truncation, reset, and longest-trigger priority")
    func snippetMatcherEdgeCases() {
        let matcher = SnippetMatcher(maxBufferLength: 16)
        let snippets = [
            TextSnippet(trigger: "date", replacement: "SHORT"),
            TextSnippet(trigger: ";date", replacement: "LONG")
        ]
        #expect(matcher.append(";date", snippets: snippets)?.expandedText == "LONG")

        _ = matcher.append("abcdefghijklmnop", snippets: snippets)
        matcher.reset()
        #expect(matcher.append("te", snippets: snippets) == nil)
    }

    @Test("ClipboardFilter classifies types and preserves pins across overflow")
    func clipboardFilterEdgeCases() {
        #expect(ClipboardFilter.classify("https://vorssaint.com") == .url)
        #expect(ClipboardFilter.classify("plain note text") == .text)

        var history: [ClipboardEntry] = []
        history = ClipboardFilter.insert(ClipboardEntry(content: "pin1", kind: .text, timestamp: Date(timeIntervalSince1970: 1), isPinned: true), into: history, limit: 5)
        for i in 2...10 {
            history = ClipboardFilter.insert(ClipboardEntry(content: "item-\(i)", kind: .text, timestamp: Date(timeIntervalSince1970: TimeInterval(i))), into: history, limit: 5)
        }
        #expect(history.count == 5)
        #expect(history.contains(where: { $0.content == "pin1" && $0.isPinned }))
    }

    @Test("CacheCleanerEngine scans and deletes safe items while skipping protected")
    func cacheCleanerScansAndProtectsEntries() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("nf_cache_test_\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let safeFile = tempRoot.appendingPathComponent("old_app_cache.bin")
        let protectedDir = tempRoot.appendingPathComponent("com.apple.bird")
        let protectedFile = protectedDir.appendingPathComponent("sync.db")
        try fm.createDirectory(at: protectedDir, withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: 4096).write(to: safeFile)
        try Data(repeating: 0xCD, count: 2048).write(to: protectedFile)

        let scan = CacheCleanerEngine.scanDirectory(at: tempRoot)
        #expect(scan.itemCount == 1)
        #expect(scan.bytes >= 4096)

        let clean = CacheCleanerEngine.cleanDirectoryContents(at: tempRoot)
        #expect(clean.deletedCount == 1)
        #expect(clean.skippedCount == 1)
        #expect(!fm.fileExists(atPath: safeFile.path))
        #expect(fm.fileExists(atPath: protectedFile.path))
    }

    @Test("CacheCleanerEngine rejects root, system, traversal, and personal paths")
    func cacheCleanerRejectsUnsafePaths() {
        let fm = FileManager.default
        let fakeRoot = fm.temporaryDirectory.appendingPathComponent("nf_safe_root")
        let docs = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/secret.txt")
        let traversal = fakeRoot.appendingPathComponent("../escape.txt")

        #expect(!CacheCleanerEngine.isSafeToDelete(url: fakeRoot, insideRoot: fakeRoot))
        #expect(!CacheCleanerEngine.isSafeToDelete(url: URL(fileURLWithPath: "/System/Library"), insideRoot: URL(fileURLWithPath: "/")))
        #expect(!CacheCleanerEngine.isSafeToDelete(url: docs, insideRoot: fakeRoot))
        #expect(!CacheCleanerEngine.isSafeToDelete(url: traversal, insideRoot: fakeRoot))
        #expect(!CacheCleanerEngine.isSafeToDelete(url: fakeRoot.appendingPathComponent("com.notchforge.app"), insideRoot: fakeRoot))
        #expect(CacheCleanerEngine.isSafeToDelete(url: fakeRoot.appendingPathComponent("com.example.cache"), insideRoot: fakeRoot))
    }

    @Test("CacheCleanerEngine respects minAgeSeconds window")
    func cacheCleanerRespectsMinAge() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("nf_age_test_\(UUID().uuidString)")
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let oldFile = tempRoot.appendingPathComponent("old.tmp")
        let newFile = tempRoot.appendingPathComponent("new.tmp")
        try Data(repeating: 0x01, count: 1024).write(to: oldFile)
        try Data(repeating: 0x02, count: 1024).write(to: newFile)

        let past = Date().addingTimeInterval(-3600)
        try fm.setAttributes([.modificationDate: past], ofItemAtPath: oldFile.path)

        let clean = CacheCleanerEngine.cleanDirectoryContents(at: tempRoot, minAgeSeconds: 600)
        #expect(clean.deletedCount == 1)
        #expect(clean.skippedCount == 1)
        #expect(!fm.fileExists(atPath: oldFile.path))
        #expect(fm.fileExists(atPath: newFile.path))
    }

    @Test("CacheCleanerEngine formats bytes cleanly")
    func cacheCleanerFormatsBytes() {
        #expect(!CacheCleanerEngine.formatBytes(0).isEmpty)
        #expect(!CacheCleanerEngine.formatBytes(1_048_576).isEmpty)
    }

    // MARK: - MediaTitleParser & BatteryTelemetryMath
    @Test("MediaTitleParser detects media URLs, extracts YouTube ID, and cleans titles")
    func mediaTitleParserHandlesYouTubeAndSites() {
        #expect(MediaTitleParser.isMediaURL("https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        #expect(MediaTitleParser.isMediaURL("https://youtu.be/dQw4w9WgXcQ"))
        #expect(MediaTitleParser.isMediaURL("https://www.youtube.com/shorts/abc123DEF45"))
        #expect(!MediaTitleParser.isMediaURL("https://github.com/vorssaint/vorssaint-utils"))

        #expect(MediaTitleParser.extractYouTubeVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10") == "dQw4w9WgXcQ")
        #expect(MediaTitleParser.extractYouTubeVideoID(from: "https://youtu.be/dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        #expect(MediaTitleParser.extractYouTubeVideoID(from: "https://www.youtube.com/shorts/abc123DEF45") == "abc123DEF45")

        let parsed = MediaTitleParser.parseBrowserTab(
            title: "(3) SwiftUI Tutorial - YouTube",
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            browserName: "Google Chrome"
        )
        #expect(parsed.isMediaSite)
        #expect(parsed.title == "SwiftUI Tutorial")
        #expect(parsed.subtitle == "YouTube · Google Chrome")
        #expect(parsed.artworkURL == "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg")
    }

    @Test("BatteryTelemetryMath converts raw temperature, watts, and remaining time")
    func batteryTelemetryMathFormatting() {
        #expect(BatteryTelemetryMath.celsius(fromSmartBatteryRaw: 3120) == 31.2)
        #expect(BatteryTelemetryMath.celsius(fromSmartBatteryRaw: -10) == nil)
        let w = BatteryTelemetryMath.watts(voltageMV: 11400, amperageMA: -720)
        #expect(w != nil && abs(w! - 8.208) < 0.01)
        #expect(BatteryTelemetryMath.formatWatts(8.1, lang: .tr) == "8,1 W")
        #expect(BatteryTelemetryMath.formatWatts(8.1, lang: .en) == "8.1 W")
        #expect(BatteryTelemetryMath.formatRemainingTime(minutes: 264) == "4h 24m")
        #expect(BatteryTelemetryMath.formatRemainingTime(minutes: 42) == "42m")
    }

    // MARK: - AudioGainMath
    @Test("AudioGainMath clamps volume, computes effective gain, and determines tap need")
    func audioGainMathBasics() {
        #expect(AudioGainMath.clampVolume(-0.5) == 0.0)
        #expect(AudioGainMath.clampVolume(0.75) == 0.75)
        #expect(AudioGainMath.clampVolume(2.5) == 2.0)

        #expect(AudioGainMath.effectiveGain(volume: 0.8, isMuted: true) == 0.0)
        #expect(AudioGainMath.effectiveGain(volume: 0.0, isMuted: false) == 0.0)
        #expect(abs(AudioGainMath.effectiveGain(volume: 1.4, isMuted: false) - 1.4) < 0.001)

        #expect(!AudioGainMath.needsProcessTap(volume: 1.0, isMuted: false))
        #expect(AudioGainMath.needsProcessTap(volume: 0.5, isMuted: false))
        #expect(AudioGainMath.needsProcessTap(volume: 1.5, isMuted: false))
        #expect(AudioGainMath.needsProcessTap(volume: 1.0, isMuted: true))
    }

    @Test("AudioGainMath applies gain with soft limiting above 100%")
    func audioGainMathSoftLimiter() {
        #expect(AudioGainMath.applyGain(0.5, gain: 0.0) == 0.0)
        #expect(abs(AudioGainMath.applyGain(0.5, gain: 0.5) - 0.25) < 0.0001)
        let boosted = AudioGainMath.applyGain(0.9, gain: 2.0)
        #expect(boosted > 0.9 && boosted <= 1.0)
        let boostedNeg = AudioGainMath.applyGain(-0.9, gain: 2.0)
        #expect(boostedNeg < -0.9 && boostedNeg >= -1.0)
    }

    @Test("AudioGainMath matches exact PID, helper bundle prefixes, and Safari WebKit")
    func audioGainMathProcessMatching() {
        #expect(AudioGainMath.processMatchesApp(processBundleID: "com.other", processPID: 123, appBundleID: "com.app", appPID: 123))
        #expect(AudioGainMath.processMatchesApp(processBundleID: "com.google.Chrome.helper.renderer", processPID: 456, appBundleID: "com.google.Chrome", appPID: 100))
        #expect(AudioGainMath.processMatchesApp(processBundleID: "com.apple.WebKit.GPU", processPID: 789, appBundleID: "com.apple.Safari", appPID: 200))
        #expect(!AudioGainMath.processMatchesApp(processBundleID: "com.google.ChromeBeta", processPID: 456, appBundleID: "com.google.Chrome", appPID: 100))
        #expect(!AudioGainMath.processMatchesApp(processBundleID: "com.spotify.client", processPID: 999, appBundleID: "com.google.Chrome", appPID: 100))
    }

    @Test("AudioGainMath resolves tap buffer index and detects silent permission blocks")
    func audioGainMathTapDiagnostics() {
        #expect(AudioGainMath.tapInputBufferIndex(inputBufferCount: 0) == nil)
        #expect(AudioGainMath.tapInputBufferIndex(inputBufferCount: 1) == 0)
        #expect(AudioGainMath.tapInputBufferIndex(inputBufferCount: 2) == 1)

        #expect(!AudioGainMath.isLikelySilentPermissionBlock(isAppPlaying: false, callbackCount: 100, maxPeakSample: 0.0))
        #expect(!AudioGainMath.isLikelySilentPermissionBlock(isAppPlaying: true, callbackCount: 10, maxPeakSample: 0.0))
        #expect(!AudioGainMath.isLikelySilentPermissionBlock(isAppPlaying: true, callbackCount: 60, maxPeakSample: 0.2))
        #expect(AudioGainMath.isLikelySilentPermissionBlock(isAppPlaying: true, callbackCount: 40, maxPeakSample: 0.0))
    }

    @Test("AudioGainMath resolves tap buffer index by channel count and owning regular app PID")
    func audioGainMathTapIndexAndOwnerPID() {
        #expect(AudioGainMath.tapBufferIndex(bufferChannelCounts: [1, 2], tapChannels: 2) == 1)
        #expect(AudioGainMath.tapBufferIndex(bufferChannelCounts: [2], tapChannels: 2) == 0)
        #expect(AudioGainMath.tapBufferIndex(bufferChannelCounts: [1, 1], tapChannels: 2) == nil)
        #expect(AudioGainMath.tapBufferIndex(bufferChannelCounts: [2, 2, 1], tapChannels: 2) == 1)

        // Direct regular app
        #expect(AudioGainMath.resolveRegularAppOwnerPID(
            pid: 100,
            responsiblePID: 100,
            isRegularApp: { $0 == 100 },
            parentPID: { _ in 1 }
        ) == 100)

        // Helper attributed via responsiblePID
        #expect(AudioGainMath.resolveRegularAppOwnerPID(
            pid: 200,
            responsiblePID: 150,
            isRegularApp: { $0 == 150 },
            parentPID: { _ in 1 }
        ) == 150)

        // Helper attributed via parent chain
        let parents: [pid_t: pid_t] = [300: 250, 250: 120, 120: 1]
        #expect(AudioGainMath.resolveRegularAppOwnerPID(
            pid: 300,
            responsiblePID: 300,
            isRegularApp: { $0 == 120 },
            parentPID: { parents[$0] ?? 0 }
        ) == 120)

        // Cycle guard and unowned daemon
        let cycle: [pid_t: pid_t] = [400: 401, 401: 400]
        #expect(AudioGainMath.resolveRegularAppOwnerPID(
            pid: 400,
            responsiblePID: 400,
            isRegularApp: { _ in false },
            parentPID: { cycle[$0] ?? 0 }
        ) == nil)
    }

    // MARK: - TimerSoundSynthesizer
    @Test("TimerSoundSynthesizer clamps settings and produces valid WAV for synthesized presets")
    func timerSoundSynthesizerProducesValidWAV() {
        #expect(TimerSoundSynthesizer.clampVolume(-0.2) == 0.0)
        #expect(TimerSoundSynthesizer.clampVolume(0.65) == 0.65)
        #expect(TimerSoundSynthesizer.clampVolume(1.5) == 1.0)
        #expect(TimerSoundSynthesizer.clampRepeatCount(0) == 1)
        #expect(TimerSoundSynthesizer.clampRepeatCount(3) == 3)
        #expect(TimerSoundSynthesizer.clampRepeatCount(9) == 5)

        let synthPresets: [TimerSoundPreset] = [.pomodoroBell, .zenChime, .digitalAlarm, .crystalArpeggio]
        for preset in synthPresets {
            #expect(preset.systemSoundFileName == nil)
            let wav = TimerSoundSynthesizer.synthesizeWAV(preset: preset)
            #expect(wav != nil)
            if let data = wav {
                #expect(data.count > 44000)
                let riff = String(data: data.subdata(in: 0..<4), encoding: .ascii)
                let wave = String(data: data.subdata(in: 8..<12), encoding: .ascii)
                #expect(riff == "RIFF")
                #expect(wave == "WAVE")
                let payload = data.subdata(in: 44..<min(data.count, 44 + 4096))
                #expect(payload.contains(where: { $0 != 0 }))
            }
        }

        let sysPresets: [TimerSoundPreset] = [.systemGlass, .systemHero, .systemPing, .systemSubmarine, .systemTink]
        for preset in sysPresets {
            #expect(preset.systemSoundFileName != nil)
            #expect(TimerSoundSynthesizer.synthesizeWAV(preset: preset) == nil)
        }
    }

    // MARK: - ModuleCatalog & L10n
    @Test("ModuleCatalog has all 8 modules and valid presets")
    func modulePresetsAndCatalog() {
        #expect(ModuleCatalog.all.count == 8)
        #expect(ModulePreset.fullSuite.modules.count == 8)
        #expect(ModulePreset.islandOnly.modules == [.dynamicIsland])
        #expect(ModulePreset.developer.modules.contains(.windowManager))
        #expect(ModulePreset.developer.modules.contains(.cacheCleaner))
    }

    @Test("L10n provides both Turkish and English for every key")
    func l10nHasBothLanguagesForAllKeys() {
        #expect(L10n.allKeys.count > 80)
        for key in L10n.allKeys {
            #expect(L10n.hasBothTranslations(for: key), "Missing TR/EN translation for key: \(key)")
        }
    }
}
