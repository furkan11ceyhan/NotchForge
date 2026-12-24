import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import ScreenCaptureKit

public struct WindowItem: Identifiable, Equatable {
    public let id: String
    public let cgWindowID: CGWindowID?
    public let ownerPID: pid_t
    public let bundleID: String
    public let appName: String
    public let title: String
    public let isMinimized: Bool
    public let axIndex: Int
    public let appIcon: NSImage

    public static func == (lhs: WindowItem, rhs: WindowItem) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.isMinimized == rhs.isMinimized
    }
}

public struct BrowserTabItem: Identifiable, Equatable {
    public let id: String
    public let windowIndex: Int
    public let tabIndex: Int
    public let title: String
    public let url: String
    public let isActive: Bool
}

public enum WindowEnumerator {
    public static let supportedBrowsers: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac"
    ]

    private struct CGWindowEntry {
        let id: CGWindowID
        let pid: pid_t
        let ownerName: String
        let title: String
        let bounds: CGRect
        let zOrder: Int
        let isOnScreen: Bool
    }

    /// Enumerates all visible, off-Space, fullscreen, and minimized windows across all running regular apps.
    public static func enumerateAllWindows() -> [WindowItem] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        let appByPID = Dictionary(uniqueKeysWithValues: runningApps.map { ($0.processIdentifier, $0) })
        let regularPIDs = Set(appByPID.keys)
        let cgEntries = fetchCGWindowEntries(excludingPID: ownPID, allowedPIDs: regularPIDs)

        // Order apps by their topmost CG window (on-screen first, then off-Space/fullscreen).
        var appOrder: [pid_t] = []
        var seenPIDs = Set<pid_t>()
        for entry in cgEntries where entry.isOnScreen && appByPID[entry.pid] != nil {
            if seenPIDs.insert(entry.pid).inserted {
                appOrder.append(entry.pid)
            }
        }
        for entry in cgEntries where appByPID[entry.pid] != nil {
            if seenPIDs.insert(entry.pid).inserted {
                appOrder.append(entry.pid)
            }
        }
        for app in runningApps where !seenPIDs.contains(app.processIdentifier) {
            appOrder.append(app.processIdentifier)
        }

        let axTrusted = AXIsProcessTrusted()
        var results: [WindowItem] = []

        for pid in appOrder {
            guard let app = appByPID[pid] else { continue }
            let appCG = cgEntries.filter { $0.pid == pid }
            let appName = app.localizedName ?? "App"
            let bundleID = app.bundleIdentifier ?? ""
            let icon = app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()

            var matchedCGIDs = Set<CGWindowID>()
            if axTrusted {
                let axResult = enumerateAXWindows(for: app, cgMatches: appCG)
                results.append(contentsOf: axResult.items)
                matchedCGIDs = axResult.matchedCGIDs
            }

            // Append any real CG windows from other Spaces / fullscreen Spaces omitted by AXUIElement.
            let extraCG = appCG.filter { !matchedCGIDs.contains($0.id) }
            // Keep at most the real unmatched windows (avoid Chrome duplicating helper surfaces with identical empty titles).
            if !extraCG.isEmpty {
                let existingCountForPID = results.filter { $0.ownerPID == pid }.count
                var seenEmptyBounds = Set<String>()
                for (idx, cg) in extraCG.enumerated() {
                    if cg.title.isEmpty {
                        let key = "\(Int(cg.bounds.width))x\(Int(cg.bounds.height))"
                        if seenEmptyBounds.contains(key) { continue }
                        seenEmptyBounds.insert(key)
                    }
                    // Skip synthetic duplicate when AX already returned an identical-count window set with no CG match.
                    if axTrusted && existingCountForPID > 0 && cg.title.isEmpty && !cg.isOnScreen {
                        continue
                    }
                    results.append(
                        WindowItem(
                            id: "\(pid)-cg-\(cg.id)",
                            cgWindowID: cg.id,
                            ownerPID: pid,
                            bundleID: bundleID,
                            appName: appName,
                            title: cg.title.isEmpty ? appName : cg.title,
                            isMinimized: false,
                            axIndex: idx,
                            appIcon: icon
                        )
                    )
                }
            }
        }

        return results
    }

    /// Enumerates all open, off-Space, and minimized windows for a single application (used by Dock Hover Preview).
    public static func windows(for app: NSRunningApplication) -> [WindowItem] {
        let pid = app.processIdentifier
        let cgEntries = fetchCGWindowEntries(excludingPID: ProcessInfo.processInfo.processIdentifier, allowedPIDs: [pid])
        let appName = app.localizedName ?? "App"
        let bundleID = app.bundleIdentifier ?? ""
        let icon = app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()

        var items: [WindowItem] = []
        var matchedCGIDs = Set<CGWindowID>()

        if AXIsProcessTrusted() {
            let axRes = enumerateAXWindows(for: app, cgMatches: cgEntries)
            items.append(contentsOf: axRes.items)
            matchedCGIDs = axRes.matchedCGIDs
        }

        for (idx, cg) in cgEntries.filter({ !matchedCGIDs.contains($0.id) }).enumerated() {
            if !items.isEmpty && cg.title.isEmpty && !cg.isOnScreen { continue }
            items.append(
                WindowItem(
                    id: "\(pid)-cg-\(cg.id)",
                    cgWindowID: cg.id,
                    ownerPID: pid,
                    bundleID: bundleID,
                    appName: appName,
                    title: cg.title.isEmpty ? appName : cg.title,
                    isMinimized: false,
                    axIndex: idx,
                    appIcon: icon
                )
            )
        }
        return items
    }

    private static func fetchCGWindowEntries(excludingPID ownPID: pid_t, allowedPIDs: Set<pid_t>) -> [CGWindowEntry] {
        // Include off-Space and fullscreen windows so Chrome in other Spaces is always detected.
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var entries: [CGWindowEntry] = []
        for (idx, info) in list.enumerated() {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  allowedPIDs.contains(pid),
                  let wid = info[kCGWindowNumber as String] as? CGWindowID,
                  let ownerName = info[kCGWindowOwnerName as String] as? String,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 200, bounds.height >= 120, bounds.origin.y >= -20
            else { continue }
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            if alpha < 0.05 { continue }
            let title = (info[kCGWindowName as String] as? String) ?? ""
            let isOnScreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
            entries.append(
                CGWindowEntry(
                    id: wid,
                    pid: pid,
                    ownerName: ownerName,
                    title: title,
                    bounds: bounds,
                    zOrder: idx,
                    isOnScreen: isOnScreen
                )
            )
        }
        return entries
    }

    private static func enumerateAXWindows(for app: NSRunningApplication, cgMatches: [CGWindowEntry]) -> (items: [WindowItem], matchedCGIDs: Set<CGWindowID>) {
        let pid = app.processIdentifier
        let appName = app.localizedName ?? "App"
        let bundleID = app.bundleIdentifier ?? ""
        let icon = app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()

        let axApp = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement]
        else { return ([], []) }

        var usedCGIDs = Set<CGWindowID>()
        var items: [WindowItem] = []

        for (index, axWin) in axWindows.enumerated() {
            var subroleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXSubroleAttribute as CFString, &subroleRef)
            if let subrole = subroleRef as? String,
               subrole != kAXStandardWindowSubrole && subrole != kAXDialogSubrole {
                continue
            }

            var sizeVal: CFTypeRef?
            if AXUIElementCopyAttributeValue(axWin, kAXSizeAttribute as CFString, &sizeVal) == .success,
               let axSize = sizeVal {
                var size = CGSize.zero
                AXValueGetValue(axSize as! AXValue, .cgSize, &size)
                if size.width < 120 || size.height < 80 { continue }
            }

            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
            let rawTitle = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var minRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minRef)
            let isMinimized = (minRef as? Bool) ?? false

            var matchedCG: CGWindowID?
            if !isMinimized {
                if let exact = cgMatches.first(where: { !usedCGIDs.contains($0.id) && !$0.title.isEmpty && $0.title == rawTitle }) {
                    matchedCG = exact.id
                    usedCGIDs.insert(exact.id)
                } else if let fallback = cgMatches.first(where: { !usedCGIDs.contains($0.id) }) {
                    matchedCG = fallback.id
                    usedCGIDs.insert(fallback.id)
                }
            }

            let displayTitle = rawTitle.isEmpty ? appName : rawTitle
            items.append(
                WindowItem(
                    id: "\(pid)-ax-\(index)-\(matchedCG ?? 0)",
                    cgWindowID: matchedCG,
                    ownerPID: pid,
                    bundleID: bundleID,
                    appName: appName,
                    title: displayTitle,
                    isMinimized: isMinimized,
                    axIndex: index,
                    appIcon: icon
                )
            )
        }
        return (items, usedCGIDs)
    }

    // MARK: - Window Actions

    public static func focusWindow(_ item: WindowItem) {
        guard let app = NSRunningApplication(processIdentifier: item.ownerPID) else { return }
        if AXIsProcessTrusted(), let axWin = findAXWindow(for: item) {
            if item.isMinimized {
                AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            app.unhide()
            app.activate(options: [.activateAllWindows])
            AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        } else {
            app.unhide()
            app.activate()
        }
    }

    public static func toggleMinimize(_ item: WindowItem) {
        guard AXIsProcessTrusted(), let axWin = findAXWindow(for: item) else { return }
        let next: CFBoolean = item.isMinimized ? kCFBooleanFalse : kCFBooleanTrue
        AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, next)
    }

    public static func closeWindow(_ item: WindowItem) {
        guard AXIsProcessTrusted(), let axWin = findAXWindow(for: item) else { return }
        var closeBtnRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &closeBtnRef) == .success,
           let closeBtn = closeBtnRef {
            AXUIElementPerformAction(closeBtn as! AXUIElement, kAXPressAction as CFString)
        }
    }

    private static func findAXWindow(for item: WindowItem) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(item.ownerPID)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement],
              !axWindows.isEmpty
        else { return nil }

        // Prefer matching by title first.
        for axWin in axWindows {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
            let title = (titleRef as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !title.isEmpty && title == item.title {
                return axWin
            }
        }
        // Fallback to stored index.
        if item.axIndex < axWindows.count {
            return axWindows[item.axIndex]
        }
        return axWindows.first
    }

    // MARK: - ScreenCaptureKit Thumbnails (never prompts!)

    public static func fetchThumbnails(
        for items: [WindowItem],
        completion: @escaping ([CGWindowID: NSImage]) -> Void
    ) {
        // Never trigger OS Screen Recording prompt unexpectedly on hover or Cmd+Tab.
        guard CGPreflightScreenCaptureAccess() else {
            DispatchQueue.main.async { completion([:]) }
            return
        }
        let targetIDs = Set(items.compactMap(\.cgWindowID))
        guard !targetIDs.isEmpty else {
            DispatchQueue.main.async { completion([:]) }
            return
        }

        Task.detached(priority: .userInitiated) {
            var result: [CGWindowID: NSImage] = [:]
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else {
                await MainActor.run { completion([:]) }
                return
            }

            for scWin in content.windows where targetIDs.contains(scWin.windowID) {
                let filter = SCContentFilter(desktopIndependentWindow: scWin)
                let config = SCStreamConfiguration()
                config.width = 360
                config.height = 220
                config.showsCursor = false
                config.scalesToFit = true
                if let cgImg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                    result[scWin.windowID] = NSImage(cgImage: cgImg, size: NSSize(width: 180, height: 110))
                }
            }

            let captured = result
            await MainActor.run {
                completion(captured)
            }
        }
    }

    // MARK: - Browser Tab Previews

    public static func fetchBrowserTabs(
        for app: NSRunningApplication,
        completion: @escaping ([BrowserTabItem]) -> Void
    ) {
        guard let bundleID = app.bundleIdentifier, supportedBrowsers.contains(bundleID) else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let source: String?
            switch bundleID {
            case "com.apple.Safari":
                source = """
                tell application "Safari"
                    set outText to ""
                    set wIdx to 1
                    repeat with w in windows
                        set curTab to index of current tab of w
                        set tIdx to 1
                        repeat with t in tabs of w
                            set tTitle to name of t
                            set tURL to ""
                            try
                                set tURL to URL of t
                            end try
                            set isAct to (tIdx = curTab)
                            set outText to outText & wIdx & "|||" & tIdx & "|||" & isAct & "|||" & tTitle & "|||" & tURL & linefeed
                            set tIdx to tIdx + 1
                            if tIdx > 18 then exit repeat
                        end repeat
                        set wIdx to wIdx + 1
                        if wIdx > 3 then exit repeat
                    end repeat
                    return outText
                end tell
                """
            case "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser":
                let appName = app.localizedName ?? "Google Chrome"
                source = """
                tell application "\(appName)"
                    set outText to ""
                    set wIdx to 1
                    repeat with w in windows
                        set curTab to active tab index of w
                        set tIdx to 1
                        repeat with t in tabs of w
                            set tTitle to title of t
                            set tURL to URL of t
                            set isAct to (tIdx = curTab)
                            set outText to outText & wIdx & "|||" & tIdx & "|||" & isAct & "|||" & tTitle & "|||" & tURL & linefeed
                            set tIdx to tIdx + 1
                            if tIdx > 18 then exit repeat
                        end repeat
                        set wIdx to wIdx + 1
                        if wIdx > 3 then exit repeat
                    end repeat
                    return outText
                end tell
                """
            default:
                source = nil
            }

            guard let scriptSource = source,
                  let script = NSAppleScript(source: scriptSource)
            else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            var err: NSDictionary?
            let res = script.executeAndReturnError(&err)
            guard err == nil, let raw = res.stringValue, !raw.isEmpty else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            var tabs: [BrowserTabItem] = []
            for line in raw.components(separatedBy: .newlines) {
                let parts = line.components(separatedBy: "|||")
                guard parts.count >= 5,
                      let wIdx = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                      let tIdx = Int(parts[1].trimmingCharacters(in: .whitespaces))
                else { continue }
                let isActive = parts[2].trimmingCharacters(in: .whitespaces).lowercased() == "true"
                let title = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
                let url = parts[4].trimmingCharacters(in: .whitespacesAndNewlines)
                tabs.append(
                    BrowserTabItem(
                        id: "\(bundleID)-\(wIdx)-\(tIdx)",
                        windowIndex: wIdx,
                        tabIndex: tIdx,
                        title: title.isEmpty ? (URL(string: url)?.host ?? "Tab") : title,
                        url: url,
                        isActive: isActive
                    )
                )
            }

            DispatchQueue.main.async {
                completion(tabs)
            }
        }
    }

    public static func activateBrowserTab(_ tab: BrowserTabItem, bundleID: String, appName: String) {
        let source: String?
        switch bundleID {
        case "com.apple.Safari":
            source = """
            tell application "Safari"
                activate
                set index of window \(tab.windowIndex) to 1
                set current tab of window 1 to tab \(tab.tabIndex) of window 1
            end tell
            """
        case "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser":
            source = """
            tell application "\(appName)"
                activate
                set index of window \(tab.windowIndex) to 1
                set active tab index of window 1 to \(tab.tabIndex)
            end tell
            """
        default:
            source = nil
        }

        guard let scriptSource = source else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: scriptSource)?.executeAndReturnError(&err)
        }
    }
}
