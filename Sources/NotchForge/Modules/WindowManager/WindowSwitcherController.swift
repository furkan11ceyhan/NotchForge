import AppKit
import SwiftUI
import CoreGraphics
import NotchForgeCore

public final class WindowSwitcherState: ObservableObject {
    @Published public var isVisible: Bool = false
    @Published public var windows: [WindowItem] = []
    @Published public var selectedIndex: Int = 0
    @Published public var thumbnails: [CGWindowID: NSImage] = [:]
}

private final class WindowSwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

public final class WindowSwitcherController {
    public static let shared = WindowSwitcherController()

    public let state = WindowSwitcherState()
    private var panel: WindowSwitcherPanel?
    private var hostingView: NSHostingView<WindowSwitcherView>?
    private var commandKeyWatchTimer: Timer?

    private init() {}

    public var isVisible: Bool { state.isVisible }

    public func open(reverse: Bool = false) {
        let items = Array(WindowEnumerator.enumerateAllWindows().prefix(18))
        guard !items.isEmpty else { return }

        state.windows = items
        state.thumbnails = [:]
        if items.count > 1 {
            state.selectedIndex = reverse ? items.count - 1 : 1
        } else {
            state.selectedIndex = 0
        }
        state.isVisible = true

        ensurePanel()
        resizeAndCenterPanel(itemCount: items.count)
        panel?.orderFrontRegardless()
        startCommandKeyWatch()

        WindowEnumerator.fetchThumbnails(for: items) { [weak self] map in
            guard let self = self, self.state.isVisible else { return }
            self.state.thumbnails = map
        }
    }

    public func step(delta: Int) {
        let count = state.windows.count
        guard count > 0 else { return }
        let next = (state.selectedIndex + delta) % count
        state.selectedIndex = next >= 0 ? next : next + count
    }

    public func commitSelection() {
        guard state.isVisible, state.selectedIndex >= 0, state.selectedIndex < state.windows.count else {
            cancel()
            return
        }
        let target = state.windows[state.selectedIndex]
        cancel()
        WindowEnumerator.focusWindow(target)
    }

    public func closeSelected() {
        guard state.isVisible, state.selectedIndex >= 0, state.selectedIndex < state.windows.count else { return }
        let target = state.windows[state.selectedIndex]
        WindowEnumerator.closeWindow(target)
        state.windows.remove(at: state.selectedIndex)
        if state.windows.isEmpty {
            cancel()
        } else {
            state.selectedIndex = min(state.selectedIndex, state.windows.count - 1)
            resizeAndCenterPanel(itemCount: state.windows.count)
        }
    }

    public func toggleMinimizeSelected() {
        guard state.isVisible, state.selectedIndex >= 0, state.selectedIndex < state.windows.count else { return }
        let target = state.windows[state.selectedIndex]
        WindowEnumerator.toggleMinimize(target)
        let updated = WindowItem(
            id: target.id,
            cgWindowID: target.cgWindowID,
            ownerPID: target.ownerPID,
            bundleID: target.bundleID,
            appName: target.appName,
            title: target.title,
            isMinimized: !target.isMinimized,
            axIndex: target.axIndex,
            appIcon: target.appIcon
        )
        state.windows[state.selectedIndex] = updated
    }

    public func selectAndFocus(_ item: WindowItem) {
        cancel()
        WindowEnumerator.focusWindow(item)
    }

    public func cancel() {
        stopCommandKeyWatch()
        state.isVisible = false
        panel?.orderOut(nil)
    }

    private func startCommandKeyWatch() {
        stopCommandKeyWatch()
        commandKeyWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
            guard let self = self, self.state.isVisible else {
                self?.stopCommandKeyWatch()
                return
            }
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if !flags.contains(.maskCommand) {
                self.commitSelection()
            }
        }
    }

    private func stopCommandKeyWatch() {
        commandKeyWatchTimer?.invalidate()
        commandKeyWatchTimer = nil
    }

    private func ensurePanel() {
        if panel != nil { return }
        let root = WindowSwitcherView(
            state: state,
            onSelect: { [weak self] item in self?.selectAndFocus(item) },
            onClose: { [weak self] item in
                WindowEnumerator.closeWindow(item)
                self?.state.windows.removeAll { $0.id == item.id }
                if self?.state.windows.isEmpty == true {
                    self?.cancel()
                }
            },
            onMinimize: { [weak self] item in
                WindowEnumerator.toggleMinimize(item)
                if let idx = self?.state.windows.firstIndex(where: { $0.id == item.id }) {
                    let t = self!.state.windows[idx]
                    self?.state.windows[idx] = WindowItem(
                        id: t.id, cgWindowID: t.cgWindowID, ownerPID: t.ownerPID,
                        bundleID: t.bundleID, appName: t.appName, title: t.title,
                        isMinimized: !t.isMinimized, axIndex: t.axIndex, appIcon: t.appIcon
                    )
                }
            }
        )
        let host = NSHostingView(rootView: root)
        let p = WindowSwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu + 2
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.contentView = host

        self.hostingView = host
        self.panel = p
    }

    private func resizeAndCenterPanel(itemCount: Int) {
        guard let panel = panel else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let columns = min(max(1, itemCount), 6)
        let rows = min(3, Int(ceil(Double(itemCount) / Double(columns))))
        let width = min(visible.width - 60, CGFloat(columns) * 184 + 36)
        let height = min(visible.height - 80, CGFloat(rows) * 158 + 72)

        let frame = CGRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: true)
        hostingView?.frame = CGRect(origin: .zero, size: frame.size)
    }
}

private struct WindowSwitcherView: View {
    @ObservedObject var state: WindowSwitcherState
    @ObservedObject var settings = AppSettings.shared

    let onSelect: (WindowItem) -> Void
    let onClose: (WindowItem) -> Void
    let onMinimize: (WindowItem) -> Void

    var body: some View {
        let cols = min(max(1, state.windows.count), 6)
        let gridColumns = Array(repeating: GridItem(.fixed(172), spacing: 10), count: cols)

        VStack(spacing: 10) {
            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(Array(state.windows.prefix(18).enumerated()), id: \.element.id) { index, item in
                    let isSelected = index == state.selectedIndex
                    let thumb = item.cgWindowID.flatMap { state.thumbnails[$0] }

                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            Group {
                                if let thumb = thumb {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.white.opacity(0.08))
                                        Image(nsImage: item.appIcon)
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 48, height: 48)
                                    }
                                }
                            }
                            .frame(width: 156, height: 94)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .opacity(item.isMinimized ? 0.55 : 1.0)

                            if item.isMinimized {
                                Text(settings.t("win.minimized"))
                                    .font(.system(size: 8.5, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.85), in: Capsule())
                                    .foregroundStyle(.white)
                                    .padding(5)
                            }
                        }

                        HStack(spacing: 5) {
                            Image(nsImage: item.appIcon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(item.appName)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Button {
                                onMinimize(item)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                            Button {
                                onClose(item)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .frame(width: 172, height: 146)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? Color.cyan.opacity(0.24) : Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isSelected ? Color.cyan : Color.white.opacity(0.08), lineWidth: isSelected ? 2 : 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelect(item)
                    }
                }
            }

            Text(settings.t("win.switcher_hint"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.black.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}
