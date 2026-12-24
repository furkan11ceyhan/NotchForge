import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import Combine
import NotchForgeCore

public struct ManagedWindowInfo: Identifiable, Equatable {
    public let id: CGWindowID
    public let ownerPID: pid_t
    public let appName: String
    public let title: String
    public let bounds: CGRect
}

public final class WindowManagerModule: ObservableObject, ToolkitModule {
    public static let shared = WindowManagerModule()

    public let id: ToolkitModuleID = .windowManager
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var openWindows: [ManagedWindowInfo] = []
    @Published public private(set) var windowItems: [WindowItem] = []

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var dragMonitor: Any?
    private var mouseUpMonitor: Any?
    private var previewPanel: NSPanel?
    private var pendingEdgeAction: WindowSnapAction?
    private var savedFrames: [String: CGRect] = [:]
    private var quitWatcherTimer: Timer?
    private var pidsSeenWithWindows: Set<pid_t> = []
    private var pendingEmptyWindowPIDs: Set<pid_t> = []
    private var cancellables = Set<AnyCancellable>()

    private static let quitExemptBundles: Set<String> = [
        "com.apple.finder",
        "com.notchforge.app",
        "com.apple.systempreferences"
    ]

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshWindows()
        installEventTap()
        installEdgeDragMonitors()
        syncDockPreview()
        syncQuitWatcher()

        AppSettings.shared.$dockHoverPreviewEnabled
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncDockPreview()
            }
            .store(in: &cancellables)

        AppSettings.shared.$quitOnLastWindowClose
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncQuitWatcher()
            }
            .store(in: &cancellables)

        PermissionManager.shared.$accessibilityGranted
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] granted in
                guard let self = self, self.isRunning else { return }
                if granted && self.eventTap == nil {
                    self.installEventTap()
                }
                self.syncQuitWatcher()
            }
            .store(in: &cancellables)
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        cancellables.removeAll()
        removeEventTap()
        removeEdgeDragMonitors()
        stopQuitWatcher()
        DockPreviewController.shared.stop()
        WindowSwitcherController.shared.cancel()
        hideSnapPreview()
    }

    private func syncDockPreview() {
        if isRunning && AppSettings.shared.dockHoverPreviewEnabled {
            DockPreviewController.shared.start()
        } else {
            DockPreviewController.shared.stop()
        }
    }

    private func syncQuitWatcher() {
        if isRunning && AppSettings.shared.quitOnLastWindowClose && AXIsProcessTrusted() {
            startQuitWatcher()
        } else {
            stopQuitWatcher()
        }
    }

    private func startQuitWatcher() {
        guard quitWatcherTimer == nil else { return }
        quitWatcherTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.checkAppsForLastWindowClose()
        }
    }

    private func stopQuitWatcher() {
        quitWatcherTimer?.invalidate()
        quitWatcherTimer = nil
        pidsSeenWithWindows.removeAll()
        pendingEmptyWindowPIDs.removeAll()
    }

    private func checkAppsForLastWindowClose() {
        guard isRunning, AppSettings.shared.quitOnLastWindowClose, AXIsProcessTrusted() else {
            stopQuitWatcher()
            return
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular &&
            $0.processIdentifier != ownPID &&
            !Self.quitExemptBundles.contains($0.bundleIdentifier ?? "")
        }
        let activePIDs = Set(apps.map(\.processIdentifier))
        pidsSeenWithWindows = pidsSeenWithWindows.intersection(activePIDs)
        pendingEmptyWindowPIDs = pendingEmptyWindowPIDs.intersection(activePIDs)

        for app in apps {
            let pid = app.processIdentifier
            let wins = WindowEnumerator.windows(for: app)
            if !wins.isEmpty {
                pidsSeenWithWindows.insert(pid)
                pendingEmptyWindowPIDs.remove(pid)
            } else if pidsSeenWithWindows.contains(pid) && !app.isHidden {
                if pendingEmptyWindowPIDs.contains(pid) {
                    let appName = app.localizedName ?? "App"
                    app.terminate()
                    pidsSeenWithWindows.remove(pid)
                    pendingEmptyWindowPIDs.remove(pid)
                    if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                        IslandState.shared.postHUD(
                            IslandHUDNotification(
                                symbolName: "xmark.app.fill",
                                title: appName,
                                subtitle: AppSettings.shared.t("win.quit_last_window"),
                                accentColor: .orange,
                                duration: 2.0
                            )
                        )
                    }
                } else {
                    pendingEmptyWindowPIDs.insert(pid)
                }
            }
        }
    }

    public func refreshWindows() {
        let items = WindowEnumerator.enumerateAllWindows()
        let mapped = items.map { item in
            ManagedWindowInfo(
                id: item.cgWindowID ?? UInt32(abs(item.id.hashValue % 900_000) + 1000),
                ownerPID: item.ownerPID,
                appName: item.appName,
                title: item.title,
                bounds: .zero
            )
        }
        DispatchQueue.main.async {
            self.windowItems = items
            self.openWindows = mapped
        }
    }

    public func focusWindowItem(_ item: WindowItem) {
        WindowEnumerator.focusWindow(item)
    }

    public func focusWindow(_ win: ManagedWindowInfo) {
        if let item = windowItems.first(where: { $0.ownerPID == win.ownerPID && $0.title == win.title }) {
            WindowEnumerator.focusWindow(item)
            return
        }
        guard let app = NSRunningApplication(processIdentifier: win.ownerPID) else { return }
        app.unhide()
        app.activate(options: [.activateAllWindows])
    }

    public func snapFrontmostWindow(_ action: WindowSnapAction) {
        guard AXIsProcessTrusted() else {
            PermissionManager.shared.request(.accessibility)
            return
        }
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return }

        let axApp = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
              let axWin = focusedRef
        else { return }
        let windowElement = axWin as! AXUIElement

        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let currentAX = readAXFrame(of: windowElement)
        let currentAppKit = currentAX.map { WindowSnapCalculator.appKitFrame(fromAX: $0, primaryScreenHeight: primaryHeight) }

        var titleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(windowElement, kAXTitleAttribute as CFString, &titleRef)
        let windowKey = "\(frontApp.processIdentifier):\((titleRef as? String) ?? "")"

        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let currentScreenIndex: Int = {
            if let frame = currentAppKit {
                let center = CGPoint(x: frame.midX, y: frame.midY)
                if let idx = screens.firstIndex(where: { $0.frame.contains(center) }) {
                    return idx
                }
            }
            if let main = NSScreen.main, let idx = screens.firstIndex(of: main) {
                return idx
            }
            return 0
        }()

        let targetScreen = screens[currentScreenIndex]
        let gap = CGFloat(AppSettings.shared.windowGap)
        let targetAppKitFrame: CGRect

        switch action {
        case .restore:
            guard let restored = savedFrames[windowKey] else { return }
            targetAppKitFrame = restored

        case .nextDisplay, .previousDisplay:
            guard screens.count > 1, let cur = currentAppKit else { return }
            savedFrames[windowKey] = cur
            let delta = action == .nextDisplay ? 1 : -1
            let nextIdx = (currentScreenIndex + delta + screens.count) % screens.count
            targetAppKitFrame = WindowSnapCalculator.moveFrameBetweenDisplays(
                currentFrame: cur,
                fromVisible: targetScreen.visibleFrame,
                toVisible: screens[nextIdx].visibleFrame
            )

        default:
            if let cur = currentAppKit {
                savedFrames[windowKey] = cur
            }
            targetAppKitFrame = WindowSnapCalculator.appKitFrame(
                for: action,
                in: targetScreen.visibleFrame,
                currentFrame: currentAppKit,
                gap: gap
            )
        }

        let axRect = WindowSnapCalculator.axFrame(fromAppKit: targetAppKitFrame, primaryScreenHeight: primaryHeight)
        var origin = CGPoint(x: axRect.origin.x, y: axRect.origin.y)
        var size = CGSize(width: axRect.width, height: axRect.height)

        // Apply size before/after position so macOS multi-display moves always honor requested bounds.
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }

        if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: action.symbolName,
                    title: AppSettings.shared.t(action.labelKey),
                    subtitle: action.shortcutDisplay.isEmpty ? frontApp.localizedName : action.shortcutDisplay,
                    accentColor: .blue,
                    duration: 1.5
                )
            )
        }
    }

    private func readAXFrame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let p = posRef, let s = sizeRef
        else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    // MARK: - Unified CGEventTap (Rectangle shortcuts + Cmd+Tab Window Switcher)

    public func installEventTap() {
        removeEventTap()
        guard AXIsProcessTrusted() else { return }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
            let module = Unmanaged<WindowManagerModule>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = module.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            return module.handleKeyEvent(type: type, event: event)
        }

        let ptr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: ptr
        ) else { return }

        eventTap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            runLoopSource = nil
        }
        eventTap = nil
    }

    private func handleKeyEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let s = AppSettings.shared
        let flags = event.flags
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

        // Commit Cmd+Tab window switcher immediately when Command is released.
        if type == .flagsChanged {
            if WindowSwitcherController.shared.isVisible && !flags.contains(.maskCommand) {
                DispatchQueue.main.async {
                    WindowSwitcherController.shared.commitSelection()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        // Cmd+Tab Window Switcher interception (only when enabled!).
        if s.windowSwitcherCmdTabEnabled {
            let isCmdTab = keyCode == 48 && flags.contains(.maskCommand) && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
            if isCmdTab {
                let reverse = flags.contains(.maskShift)
                DispatchQueue.main.async {
                    if WindowSwitcherController.shared.isVisible {
                        WindowSwitcherController.shared.step(delta: reverse ? -1 : 1)
                    } else {
                        WindowSwitcherController.shared.open(reverse: reverse)
                    }
                }
                return nil
            }

            if WindowSwitcherController.shared.isVisible {
                switch keyCode {
                case 123: // Left Arrow
                    DispatchQueue.main.async { WindowSwitcherController.shared.step(delta: -1) }
                    return nil
                case 124: // Right Arrow
                    DispatchQueue.main.async { WindowSwitcherController.shared.step(delta: 1) }
                    return nil
                case 53: // Escape
                    DispatchQueue.main.async { WindowSwitcherController.shared.cancel() }
                    return nil
                case 36: // Return
                    DispatchQueue.main.async { WindowSwitcherController.shared.commitSelection() }
                    return nil
                case 13: // W — close selected window
                    DispatchQueue.main.async { WindowSwitcherController.shared.closeSelected() }
                    return nil
                case 46: // M — minimize/restore selected window
                    DispatchQueue.main.async { WindowSwitcherController.shared.toggleMinimizeSelected() }
                    return nil
                default:
                    break
                }
            }
        }

        // 1-to-1 Rectangle keyboard shortcuts.
        if s.windowShortcutsEnabled {
            var mask = KeyModifierMask()
            if flags.contains(.maskControl) { mask.insert(.control) }
            if flags.contains(.maskAlternate) { mask.insert(.option) }
            if flags.contains(.maskShift) { mask.insert(.shift) }
            if flags.contains(.maskCommand) { mask.insert(.command) }

            if let action = RectangleShortcutMatcher.match(keyCode: keyCode, modifiers: mask) {
                DispatchQueue.main.async {
                    self.snapFrontmostWindow(action)
                }
                return nil
            }
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: - Edge Drag Snapping

    private func installEdgeDragMonitors() {
        removeEdgeDragMonitors()

        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            guard AppSettings.shared.windowEdgeSnapEnabled, AXIsProcessTrusted() else { return }
            let point = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else {
                self?.hideSnapPreview()
                return
            }
            let nearNotch = abs(point.x - screen.frame.midX) < 180 && point.y > screen.frame.maxY - 40
            if nearNotch {
                self?.hideSnapPreview()
                return
            }
            if let action = WindowSnapCalculator.edgeSnapAction(for: point, in: screen.frame, threshold: 10) {
                self?.pendingEdgeAction = action
                let previewFrame = WindowSnapCalculator.appKitFrame(for: action, in: screen.visibleFrame, gap: CGFloat(AppSettings.shared.windowGap))
                self?.showSnapPreview(frame: previewFrame)
            } else {
                self?.hideSnapPreview()
            }
        }

        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            guard let self = self, let action = self.pendingEdgeAction else { return }
            self.hideSnapPreview()
            self.pendingEdgeAction = nil
            self.snapFrontmostWindow(action)
        }
    }

    private func removeEdgeDragMonitors() {
        if let m = dragMonitor { NSEvent.removeMonitor(m); dragMonitor = nil }
        if let m = mouseUpMonitor { NSEvent.removeMonitor(m); mouseUpMonitor = nil }
    }

    private func showSnapPreview(frame: CGRect) {
        if previewPanel == nil {
            let panel = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = NSColor.systemCyan.withAlphaComponent(0.18)
            panel.level = .floating
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .transient]
            panel.contentView?.wantsLayer = true
            panel.contentView?.layer?.cornerRadius = 14
            panel.contentView?.layer?.borderWidth = 2
            panel.contentView?.layer?.borderColor = NSColor.systemCyan.withAlphaComponent(0.75).cgColor
            previewPanel = panel
        }
        previewPanel?.setFrame(frame, display: true)
        previewPanel?.orderFrontRegardless()
    }

    private func hideSnapPreview() {
        pendingEdgeAction = nil
        previewPanel?.orderOut(nil)
    }
}
