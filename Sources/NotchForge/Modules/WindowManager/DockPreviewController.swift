import AppKit
import SwiftUI
import ApplicationServices
import CoreGraphics
import NotchForgeCore

public final class DockPreviewState: ObservableObject {
    @Published public var isVisible: Bool = false
    @Published public var appName: String = ""
    @Published public var bundleID: String = ""
    @Published public var appIcon: NSImage = NSImage()
    @Published public var windows: [WindowItem] = []
    @Published public var tabs: [BrowserTabItem] = []
    @Published public var thumbnails: [CGWindowID: NSImage] = [:]
}

private final class DockPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

public final class DockPreviewController {
    public static let shared = DockPreviewController()

    public let state = DockPreviewState()
    private var panel: DockPreviewPanel?
    private var globalMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var watchTimer: Timer?
    private var dockEdgePollTimer: Timer?
    private var openWorkItem: DispatchWorkItem?
    private var closeWorkItem: DispatchWorkItem?
    private var hoveredDockRect: CGRect = .zero
    private var hoveredBundleID: String = ""
    private var pendingBundleID: String = ""
    private var pendingIconRect: CGRect = .zero
    private var isMonitoring = false

    private init() {}

    public func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.handleMouseMoved()
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.handleOutsideClick()
        }
    }

    public func stop() {
        isMonitoring = false
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        cancelOpen()
        cancelClose()
        stopWatchTimer()
        stopDockEdgePollTimer()
        hide()
    }

    private func cancelOpen() {
        openWorkItem?.cancel()
        openWorkItem = nil
        pendingBundleID = ""
        pendingIconRect = .zero
    }

    private func cancelClose() {
        closeWorkItem?.cancel()
        closeWorkItem = nil
    }

    private func hide() {
        state.isVisible = false
        hoveredBundleID = ""
        hoveredDockRect = .zero
        stopWatchTimer()
        panel?.orderOut(nil)
    }

    private func startWatchTimer() {
        guard watchTimer == nil else { return }
        let timer = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
            self?.evaluateAutoClose()
        }
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    private func stopWatchTimer() {
        watchTimer?.invalidate()
        watchTimer = nil
    }

    private func startDockEdgePollTimer() {
        guard dockEdgePollTimer == nil else { return }
        // Supports macOS auto-hidden Dock where the Dock slides up under a stationary cursor.
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.evaluateDockHover(at: NSEvent.mouseLocation)
        }
        RunLoop.main.add(timer, forMode: .common)
        dockEdgePollTimer = timer
    }

    private func stopDockEdgePollTimer() {
        dockEdgePollTimer?.invalidate()
        dockEdgePollTimer = nil
    }

    private func handleOutsideClick() {
        guard state.isVisible, let panel = panel else { return }
        let mouse = NSEvent.mouseLocation
        if !panel.frame.contains(mouse) {
            hide()
        }
    }

    private func evaluateAutoClose() {
        guard state.isVisible, let panel = panel else {
            stopWatchTimer()
            return
        }
        let mouse = NSEvent.mouseLocation
        let inDockIcon = hoveredDockRect.insetBy(dx: -10, dy: -10).contains(mouse)
        // Bridge padding so moving from Dock icon up into the preview never flickers closed.
        let inPanel = panel.frame.insetBy(dx: -14, dy: -22).contains(mouse)
        if inDockIcon || inPanel {
            cancelClose()
        } else {
            scheduleClose()
        }
    }

    private func scheduleClose() {
        guard closeWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.closeWorkItem = nil
            guard self.state.isVisible, let panel = self.panel else { return }
            let mouse = NSEvent.mouseLocation
            let inDockIcon = self.hoveredDockRect.insetBy(dx: -10, dy: -10).contains(mouse)
            let inPanel = panel.frame.insetBy(dx: -14, dy: -22).contains(mouse)
            if !inDockIcon && !inPanel {
                self.hide()
            }
        }
        closeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: work)
    }

    private func handleMouseMoved() {
        evaluateDockHover(at: NSEvent.mouseLocation)
    }

    private func evaluateDockHover(at mouse: CGPoint) {
        guard AppSettings.shared.dockHoverPreviewEnabled, AXIsProcessTrusted() else {
            stopDockEdgePollTimer()
            cancelOpen()
            if state.isVisible { hide() }
            return
        }

        // Keep open while cursor is inside the active preview panel.
        if state.isVisible, let panel = panel, panel.frame.insetBy(dx: -12, dy: -18).contains(mouse) {
            cancelClose()
            return
        }

        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else {
            stopDockEdgePollTimer()
            cancelOpen()
            if state.isVisible { scheduleClose() }
            return
        }

        let f = screen.frame
        let inDockEdge = mouse.y <= f.minY + 120 || mouse.x <= f.minX + 120 || mouse.x >= f.maxX - 120
        guard inDockEdge else {
            stopDockEdgePollTimer()
            cancelOpen()
            if state.isVisible { scheduleClose() }
            return
        }

        // Keep polling while cursor lingers near the Dock edge (crucial for auto-hide Dock).
        startDockEdgePollTimer()

        guard let target = hitTestDockApp(atAppKitPoint: mouse) else {
            cancelOpen()
            if state.isVisible { scheduleClose() }
            return
        }

        let targetID = target.app.bundleIdentifier ?? target.app.localizedName ?? "\(target.app.processIdentifier)"

        // Already showing this app's preview.
        if state.isVisible && targetID == hoveredBundleID {
            hoveredDockRect = target.iconAppKitRect
            cancelClose()
            cancelOpen()
            return
        }

        // Already waiting to open this exact app — do not reset the hover timer on mouse wiggle!
        if openWorkItem != nil && targetID == pendingBundleID {
            pendingIconRect = target.iconAppKitRect
            cancelClose()
            return
        }

        cancelClose()
        cancelOpen()
        pendingBundleID = targetID
        pendingIconRect = target.iconAppKitRect

        let delay = max(0.05, AppSettings.shared.dockHoverDelay)
        let targetApp = target.app
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let iconRect = self.pendingIconRect
            self.openWorkItem = nil
            self.pendingBundleID = ""
            self.presentPreview(for: targetApp, targetID: targetID, iconRect: iconRect, on: screen)
        }
        openWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func presentPreview(for app: NSRunningApplication, targetID: String, iconRect: CGRect, on screen: NSScreen) {
        let windows = WindowEnumerator.windows(for: app)
        let isBrowser = app.bundleIdentifier.map { WindowEnumerator.supportedBrowsers.contains($0) } ?? false

        if windows.isEmpty {
            guard isBrowser else {
                hide()
                return
            }
            WindowEnumerator.fetchBrowserTabs(for: app) { [weak self] tabs in
                guard let self = self, !tabs.isEmpty else {
                    self?.hide()
                    return
                }
                self.displayPreview(for: app, targetID: targetID, windows: [], tabs: tabs, iconRect: iconRect, on: screen, isBrowser: false)
            }
            return
        }

        displayPreview(for: app, targetID: targetID, windows: windows, tabs: [], iconRect: iconRect, on: screen, isBrowser: isBrowser)
    }

    private func displayPreview(
        for app: NSRunningApplication,
        targetID: String,
        windows: [WindowItem],
        tabs initialTabs: [BrowserTabItem],
        iconRect: CGRect,
        on screen: NSScreen,
        isBrowser: Bool
    ) {
        hoveredBundleID = targetID
        hoveredDockRect = iconRect

        state.appName = app.localizedName ?? "App"
        state.bundleID = app.bundleIdentifier ?? ""
        state.appIcon = app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
        state.windows = windows
        state.tabs = initialTabs
        state.thumbnails = [:]
        state.isVisible = true

        ensurePanel()
        positionPanel(iconRect: iconRect, on: screen, windowCount: max(1, windows.count), hasTabs: !initialTabs.isEmpty)
        panel?.orderFrontRegardless()
        startWatchTimer()

        if !windows.isEmpty {
            WindowEnumerator.fetchThumbnails(for: windows) { [weak self] map in
                guard let self = self, self.state.isVisible, self.hoveredBundleID == targetID else { return }
                self.state.thumbnails = map
            }
        }

        if isBrowser {
            WindowEnumerator.fetchBrowserTabs(for: app) { [weak self] tabs in
                guard let self = self, self.state.isVisible, self.hoveredBundleID == targetID else { return }
                self.state.tabs = tabs
                if !tabs.isEmpty {
                    self.positionPanel(iconRect: iconRect, on: screen, windowCount: max(1, self.state.windows.count), hasTabs: true)
                }
            }
        }
    }

    private func ensurePanel() {
        if panel != nil { return }
        let root = DockPreviewView(
            state: state,
            onFocusWindow: { [weak self] item in
                self?.hide()
                WindowEnumerator.focusWindow(item)
            },
            onCloseWindow: { [weak self] item in
                WindowEnumerator.closeWindow(item)
                self?.state.windows.removeAll { $0.id == item.id }
                if self?.state.windows.isEmpty == true && self?.state.tabs.isEmpty == true {
                    self?.hide()
                }
            },
            onMinimizeWindow: { [weak self] item in
                WindowEnumerator.toggleMinimize(item)
                if let idx = self?.state.windows.firstIndex(where: { $0.id == item.id }) {
                    let t = self!.state.windows[idx]
                    self?.state.windows[idx] = WindowItem(
                        id: t.id, cgWindowID: t.cgWindowID, ownerPID: t.ownerPID,
                        bundleID: t.bundleID, appName: t.appName, title: t.title,
                        isMinimized: !t.isMinimized, axIndex: t.axIndex, appIcon: t.appIcon
                    )
                }
            },
            onSelectTab: { [weak self] tab in
                guard let self = self else { return }
                let bID = self.state.bundleID
                let aName = self.state.appName
                self.hide()
                WindowEnumerator.activateBrowserTab(tab, bundleID: bID, appName: aName)
            }
        )
        let host = NSHostingView(rootView: root)
        let p = DockPreviewPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu + 5
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.acceptsMouseMovedEvents = true
        p.contentView = host
        self.panel = p
    }

    private func positionPanel(iconRect: CGRect, on screen: NSScreen, windowCount: Int, hasTabs: Bool) {
        guard let panel = panel else { return }
        let visCols = min(max(1, windowCount), 4)
        let w = min(screen.visibleFrame.width - 24, max(260, CGFloat(visCols) * 168 + 28))
        let h: CGFloat = (windowCount > 0 ? 156 : 56) + (hasTabs ? 132 : 0)

        var x = iconRect.midX - w / 2
        var y = iconRect.maxY + 12

        if iconRect.maxX <= screen.frame.minX + 120 {
            x = iconRect.maxX + 12
            y = iconRect.midY - h / 2
        } else if iconRect.minX >= screen.frame.maxX - 120 {
            x = iconRect.minX - w - 12
            y = iconRect.midY - h / 2
        }

        let clampedX = max(screen.frame.minX + 12, min(x, screen.frame.maxX - w - 12))
        let clampedY = max(screen.frame.minY + 12, min(y, screen.frame.maxY - h - 12))
        let newFrame = CGRect(x: clampedX, y: clampedY, width: w, height: h)
        panel.setFrame(newFrame, display: true)
        panel.contentView?.frame = CGRect(origin: .zero, size: newFrame.size)
    }

    // MARK: - Robust Dock AX Hit-Testing

    private func hitTestDockApp(atAppKitPoint point: CGPoint) -> (app: NSRunningApplication, iconAppKitRect: CGRect)? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let cgPoint = CGPoint(x: point.x, y: primaryHeight - point.y)
        let axDock = AXUIElementCreateApplication(dockApp.processIdentifier)

        let itemElement = findDockItemViaHitTest(axDock: axDock, cgPoint: cgPoint)
            ?? findDockItemViaListWalk(axDock: axDock, cgPoint: cgPoint)

        guard let element = itemElement else { return nil }
        guard let app = resolveRunningApp(fromDockItem: element),
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }

        let axRect = readAXRect(of: element) ?? CGRect(x: cgPoint.x - 28, y: cgPoint.y - 28, width: 56, height: 56)
        let appKitRect = CGRect(
            x: axRect.origin.x,
            y: primaryHeight - axRect.origin.y - axRect.height,
            width: axRect.width,
            height: axRect.height
        )
        return (app, appKitRect)
    }

    private func findDockItemViaHitTest(axDock: AXUIElement, cgPoint: CGPoint) -> AXUIElement? {
        var elementRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(axDock, Float(cgPoint.x), Float(cgPoint.y), &elementRef) == .success,
              let start = elementRef
        else { return nil }

        var current: AXUIElement? = start
        for _ in 0..<4 {
            guard let el = current else { break }
            if isApplicationDockItem(el) {
                return el
            }
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentRef) == .success,
               let parent = parentRef {
                current = (parent as! AXUIElement)
            } else {
                break
            }
        }
        return nil
    }

    private func findDockItemViaListWalk(axDock: AXUIElement, cgPoint: CGPoint) -> AXUIElement? {
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axDock, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let topChildren = childrenRef as? [AXUIElement]
        else { return nil }

        for child in topChildren {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard (roleRef as? String) == "AXList" else { continue }

            var itemsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                  let items = itemsRef as? [AXUIElement]
            else { continue }

            for item in items where isApplicationDockItem(item) {
                guard let rect = readAXRect(of: item) else { continue }
                let hitRect = rect.insetBy(dx: -2, dy: -6)
                if hitRect.contains(cgPoint) {
                    return item
                }
            }
        }
        return nil
    }

    private func isApplicationDockItem(_ element: AXUIElement) -> Bool {
        var subroleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
        if let subrole = subroleRef as? String, subrole == "AXApplicationDockItem" {
            return true
        }
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        if let role = roleRef as? String, role == "AXDockItem" {
            if let subrole = subroleRef as? String {
                return subrole == "AXApplicationDockItem"
            }
            return true
        }
        return false
    }

    private func readAXRect(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let p = posRef, let s = sizeRef
        else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &pos),
              AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: pos, size: size)
    }

    private func resolveRunningApp(fromDockItem element: AXUIElement) -> NSRunningApplication? {
        let regularApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        // 1. Match via kAXURLAttribute (handling CFURL, NSURL, URL, and String bridging cleanly).
        var urlRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &urlRef) == .success,
           let rawURL = urlRef {
            let resolvedURL: URL?
            if let u = rawURL as? URL {
                resolvedURL = u
            } else if let nsu = rawURL as? NSURL {
                resolvedURL = nsu as URL
            } else if CFGetTypeID(rawURL) == CFURLGetTypeID() {
                resolvedURL = (rawURL as! CFURL) as URL
            } else if let str = rawURL as? String {
                resolvedURL = URL(string: str)
            } else {
                resolvedURL = nil
            }

            if let url = resolvedURL {
                let stdURL = url.standardizedFileURL
                if let bundle = Bundle(url: stdURL), let bid = bundle.bundleIdentifier {
                    if let match = regularApps.first(where: { $0.bundleIdentifier == bid }) {
                        return match
                    }
                }
                if let match = regularApps.first(where: { $0.bundleURL?.standardizedFileURL == stdURL }) {
                    return match
                }
                let fileBase = stdURL.deletingPathExtension().lastPathComponent.lowercased()
                if !fileBase.isEmpty,
                   let match = regularApps.first(where: { ($0.localizedName ?? "").lowercased() == fileBase }) {
                    return match
                }
            }
        }

        // 2. Fallback: match via kAXTitleAttribute (stripping any badge suffix).
        var titleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleRef) == .success,
           let rawTitle = titleRef as? String {
            let cleaned = rawTitle
                .components(separatedBy: " — ").first?
                .components(separatedBy: " - ").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? rawTitle
            if let match = regularApps.first(where: { ($0.localizedName ?? "").caseInsensitiveCompare(cleaned) == .orderedSame }) {
                return match
            }
        }
        return nil
    }
}

private struct DockPreviewView: View {
    @ObservedObject var state: DockPreviewState
    @ObservedObject var settings = AppSettings.shared

    let onFocusWindow: (WindowItem) -> Void
    let onCloseWindow: (WindowItem) -> Void
    let onMinimizeWindow: (WindowItem) -> Void
    let onSelectTab: (BrowserTabItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(nsImage: state.appIcon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18)
                Text(state.appName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                Text("\(state.windows.count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .foregroundStyle(.white.opacity(0.8))
            }

            if !state.windows.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(state.windows) { item in
                            let thumb = item.cgWindowID.flatMap { state.thumbnails[$0] }
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if let thumb = thumb {
                                            Image(nsImage: thumb)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } else {
                                            ZStack {
                                                RoundedRectangle(cornerRadius: 7)
                                                    .fill(Color.white.opacity(0.08))
                                                Image(nsImage: item.appIcon)
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fit)
                                                    .frame(width: 34, height: 34)
                                            }
                                        }
                                    }
                                    .frame(width: 144, height: 80)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .opacity(item.isMinimized ? 0.55 : 1.0)

                                    HStack(spacing: 3) {
                                        Button {
                                            onMinimizeWindow(item)
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.white.opacity(0.8))
                                        }
                                        .buttonStyle(.plain)
                                        Button {
                                            onCloseWindow(item)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.white.opacity(0.8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(4)
                                }

                                Text(item.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .frame(width: 144, alignment: .leading)
                            }
                            .padding(6)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onFocusWindow(item)
                            }
                        }
                    }
                }
            }

            if !state.tabs.isEmpty {
                Divider().background(Color.white.opacity(0.14))
                Text("\(settings.t("win.tabs")) (\(state.tabs.count))")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(state.tabs) { tab in
                            Button {
                                onSelectTab(tab)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(tab.isActive ? Color.cyan : Color.white.opacity(0.25))
                                        .frame(width: 6, height: 6)
                                    Text(tab.title)
                                        .font(.system(size: 10.5, weight: tab.isActive ? .semibold : .regular))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    tab.isActive ? Color.cyan.opacity(0.18) : Color.white.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 104)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}
