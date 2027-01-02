import AppKit
import SwiftUI
import Combine

private final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

public final class NotchWindowController: NSObject {
    private var panel: IslandPanel?
    private var globalMouseMonitor: Any?
    private var globalDragMonitor: Any?
    private var globalClickMonitor: Any?
    private var localMouseMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private var hoverOpenWorkItem: DispatchWorkItem?
    private var hoverCloseWorkItem: DispatchWorkItem?
    private var expandedWatchTimer: Timer?
    private var openedFromOutside: Bool = false
    private let onOpenSettings: () -> Void

    public var anchorView: NSView? { panel?.contentView }
    private var isHiddenForFullscreen: Bool = false

    public init(onOpenSettings: @escaping () -> Void) {
        self.onOpenSettings = onOpenSettings
        super.init()
    }

    public func show() {
        if panel == nil {
            createPanel()
        }
        updateGeometry()
        applyFullscreenBehavior()
        if !isHiddenForFullscreen {
            panel?.orderFrontRegardless()
        }
        startMonitors()
        bindObservers()
    }

    public func hide() {
        stopMonitors()
        stopExpandedWatchTimer()
        cancellables.removeAll()
        cancelHoverOpen()
        cancelHoverClose()
        openedFromOutside = false
        panel?.orderOut(nil)
        panel = nil
    }

    public func toggleExpanded() {
        let state = IslandState.shared
        cancelHoverOpen()
        cancelHoverClose()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            if state.expansion == .expanded {
                openedFromOutside = false
                state.isPinned = false
                state.expansion = state.shouldStayCompact ? .compact : .idle
            } else {
                state.expansion = .expanded
                openedFromOutside = !currentHitRect().contains(NSEvent.mouseLocation)
            }
        }
        updateMousePassthrough()
        if state.expansion == .expanded {
            startExpandedWatchTimer()
        } else {
            stopExpandedWatchTimer()
        }
    }

    public func updateGeometry() {
        let settings = AppSettings.shared
        let geom = NotchGeometry.resolve(
            mode: settings.islandScreenMode,
            widthOffset: settings.islandWidthOffset,
            heightOffset: settings.islandHeightOffset
        )
        IslandState.shared.currentGeometry = geom
        panel?.setFrame(geom.windowFrame, display: true)
        updateMousePassthrough()
    }

    private func createPanel() {
        let settings = AppSettings.shared
        let geom = NotchGeometry.resolve(
            mode: settings.islandScreenMode,
            widthOffset: settings.islandWidthOffset,
            heightOffset: settings.islandHeightOffset
        )
        IslandState.shared.currentGeometry = geom

        let p = IslandPanel(
            contentRect: geom.windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .mainMenu + 3
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.acceptsMouseMovedEvents = true
        p.ignoresMouseEvents = true

        let rootView = DynamicIslandView(onOpenSettings: onOpenSettings)
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = CGRect(origin: .zero, size: geom.windowFrame.size)
        p.contentView = hosting

        self.panel = p
    }

    private func bindObservers() {
        cancellables.removeAll()
        let settings = AppSettings.shared
        let state = IslandState.shared

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateGeometry() }
            .store(in: &cancellables)

        Publishers.CombineLatest3(settings.$islandScreenMode, settings.$islandWidthOffset, settings.$islandHeightOffset)
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _, _, _ in self?.updateGeometry() }
            .store(in: &cancellables)

        settings.$islandHideInFullscreen
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyFullscreenBehavior() }
            .store(in: &cancellables)

        settings.$islandShowCompactLiveActivity
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCompactIdleState() }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Small delay so macOS settles the menu bar & window list on the new Space.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    self?.applyFullscreenBehavior()
                }
            }
            .store(in: &cancellables)

        state.$expansion
            .receive(on: DispatchQueue.main)
            .sink { [weak self] expansion in
                guard let self = self else { return }
                self.updateMousePassthrough()
                if expansion == .expanded {
                    self.startExpandedWatchTimer()
                } else {
                    self.openedFromOutside = false
                    self.cancelHoverClose()
                    self.stopExpandedWatchTimer()
                }
            }
            .store(in: &cancellables)

        IslandState.shared.$activeHUD
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateMousePassthrough()
            }
            .store(in: &cancellables)

        NowPlayingService.shared.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCompactIdleState() }
            .store(in: &cancellables)

        AudioModule.shared.$isMicMuted
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCompactIdleState() }
            .store(in: &cancellables)
    }

    private func syncCompactIdleState() {
        let state = IslandState.shared
        guard state.expansion != .expanded, state.activeHUD == nil, !state.isPinned else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            state.expansion = state.shouldStayCompact ? .compact : .idle
        }
    }

    private func startMonitors() {
        stopMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.handlePointerUpdate(isDragging: false)
        }
        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            self?.handlePointerUpdate(isDragging: true)
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.handleOutsideClick()
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.handlePointerUpdate(isDragging: event.type == .leftMouseDragged)
            return event
        }
    }

    private func stopMonitors() {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = globalDragMonitor { NSEvent.removeMonitor(m); globalDragMonitor = nil }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
    }

    private func cancelHoverOpen() {
        hoverOpenWorkItem?.cancel()
        hoverOpenWorkItem = nil
    }

    private func cancelHoverClose() {
        hoverCloseWorkItem?.cancel()
        hoverCloseWorkItem = nil
    }

    private func startExpandedWatchTimer() {
        guard expandedWatchTimer == nil else { return }
        expandedWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.evaluateExpandedAutoClose()
        }
    }

    private func stopExpandedWatchTimer() {
        expandedWatchTimer?.invalidate()
        expandedWatchTimer = nil
    }

    private func collapseIsland() {
        cancelHoverOpen()
        cancelHoverClose()
        openedFromOutside = false
        let state = IslandState.shared
        guard state.expansion == .expanded, !state.isPinned else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            state.expansion = state.shouldStayCompact ? .compact : .idle
        }
        stopExpandedWatchTimer()
    }

    private func handleOutsideClick() {
        let state = IslandState.shared
        guard state.expansion == .expanded, !state.isPinned, !state.isDragTargeted else { return }
        if !currentHitRect().contains(NSEvent.mouseLocation) {
            collapseIsland()
        }
    }

    private func scheduleAutoClose(delay: TimeInterval) {
        guard hoverCloseWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.hoverCloseWorkItem = nil
            let state = IslandState.shared
            let nowInside = self.currentHitRect().contains(NSEvent.mouseLocation)
            if !nowInside && !state.isPinned && !state.isDragTargeted {
                self.collapseIsland()
            }
        }
        hoverCloseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func evaluateExpandedAutoClose() {
        let state = IslandState.shared
        guard state.expansion == .expanded else {
            stopExpandedWatchTimer()
            return
        }
        if state.isPinned || state.isDragTargeted {
            cancelHoverClose()
            return
        }
        let inside = currentHitRect().contains(NSEvent.mouseLocation)
        if inside {
            openedFromOutside = false
            cancelHoverClose()
        } else {
            let configuredDelay = max(0.05, AppSettings.shared.islandCloseDelay)
            let delay = openedFromOutside ? max(2.0, configuredDelay) : configuredDelay
            scheduleAutoClose(delay: delay)
        }
    }

    private func currentHitRect() -> CGRect {
        let state = IslandState.shared
        let geom = state.currentGeometry
        let frame = geom.windowFrame

        switch state.expansion {
        case .idle:
            let w = geom.notchWidth + 24
            let h = geom.notchHeight + geom.topInset + 14
            return CGRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h)
        case .compact:
            if state.activeHUD != nil {
                let w = max(geom.notchWidth + 160, 348) + 20
                let h = geom.hasPhysicalNotch ? (geom.notchHeight + 60) : (60 + geom.topInset)
                return CGRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h)
            }
            let w = geom.notchWidth + 116 + 20
            let h = geom.notchHeight + geom.topInset + 18
            return CGRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h)
        case .expanded:
            let w: CGFloat = 520
            let h: CGFloat = 240 + geom.topInset
            return CGRect(x: frame.midX - w / 2, y: frame.maxY - h, width: w, height: h)
        }
    }

    private func updateMousePassthrough() {
        guard let panel = panel else { return }
        let point = NSEvent.mouseLocation
        let hitRect = currentHitRect()
        let inside = hitRect.contains(point)
        let shouldIgnore = (IslandState.shared.expansion != .expanded) && !inside
        if panel.ignoresMouseEvents != shouldIgnore {
            panel.ignoresMouseEvents = shouldIgnore
        }
    }

    private func applyFullscreenBehavior() {
        guard let panel = panel else { return }
        let hideInFullscreen = AppSettings.shared.islandHideInFullscreen
        if hideInFullscreen {
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let inFS = isTargetScreenInFullscreen()
            isHiddenForFullscreen = inFS
            if inFS {
                cancelHoverOpen()
                cancelHoverClose()
                stopExpandedWatchTimer()
                if IslandState.shared.expansion == .expanded {
                    IslandState.shared.expansion = IslandState.shared.shouldStayCompact ? .compact : .idle
                }
                panel.orderOut(nil)
            } else {
                panel.orderFrontRegardless()
            }
        } else {
            isHiddenForFullscreen = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.orderFrontRegardless()
        }
    }

    private func isTargetScreenInFullscreen() -> Bool {
        let geom = IslandState.shared.currentGeometry
        let screenFrame = geom.screenFrame
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }
            // In CG coordinates, native macOS fullscreen windows span the full screen height/width.
            if abs(bounds.width - screenFrame.width) < 4 && abs(bounds.height - screenFrame.height) < 4 {
                return true
            }
        }
        return false
    }

    private func handlePointerUpdate(isDragging: Bool) {
        if isHiddenForFullscreen { return }
        let settings = AppSettings.shared
        let state = IslandState.shared
        let point = NSEvent.mouseLocation
        let hitRect = currentHitRect()
        let inside = hitRect.contains(point)

        updateMousePassthrough()

        if isDragging && settings.islandExpandOnDrag {
            let geom = state.currentGeometry
            let dragZone = CGRect(x: geom.windowFrame.midX - 200, y: geom.windowFrame.maxY - 90, width: 400, height: 95)
            if dragZone.contains(point) {
                cancelHoverClose()
                openedFromOutside = false
                if state.expansion != .expanded || state.selectedTab != .shelf {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        state.selectedTab = .shelf
                        state.expansion = .expanded
                    }
                }
                return
            }
        }

        if inside {
            cancelHoverClose()
            openedFromOutside = false
            if settings.islandExpandOnHover && state.expansion != .expanded && hoverOpenWorkItem == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.hoverOpenWorkItem = nil
                    let nowInside = self.currentHitRect().contains(NSEvent.mouseLocation)
                    if nowInside && AppSettings.shared.islandExpandOnHover {
                        self.openedFromOutside = false
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                            IslandState.shared.expansion = .expanded
                        }
                    }
                }
                hoverOpenWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, settings.islandHoverDelay), execute: work)
            }
        } else {
            cancelHoverOpen()
            if state.expansion == .expanded && !state.isPinned && !state.isDragTargeted {
                let configuredDelay = max(0.05, settings.islandCloseDelay)
                let delay = openedFromOutside ? max(2.0, configuredDelay) : configuredDelay
                scheduleAutoClose(delay: delay)
            }
        }
    }
}
