import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import IOKit.pwr_mgt
import Combine
import NotchForgeCore

public final class InputModule: ObservableObject, ToolkitModule {
    public static let shared = InputModule()

    public let id: ToolkitModuleID = .input
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var isKeepAwakeActive: Bool = false
    @Published public private(set) var keepAwakeRemainingLabel: String = ""

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var smoothTimer: Timer?
    private var smoothVelocityY: Double = 0
    private var smoothVelocityX: Double = 0
    private var isPostingSynthetic = false

    private let snippetMatcher = SnippetMatcher()
    private var assertionID: IOPMAssertionID = 0
    private var keepAwakeEndDate: Date?
    private var keepAwakeTimer: Timer?
    private var originalMouseScaling: Double?
    private var cancellables = Set<AnyCancellable>()

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        installEventTap()

        AppSettings.shared.$disableMouseAcceleration
            .removeDuplicates()
            .sink { [weak self] disabled in
                self?.applyMouseAcceleration(disabled: disabled)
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
            }
            .store(in: &cancellables)
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        removeEventTap()
        smoothTimer?.invalidate()
        smoothTimer = nil
        cancellables.removeAll()
        if isKeepAwakeActive {
            disableKeepAwake()
        }
        if let original = originalMouseScaling {
            writeMouseScaling(original)
            originalMouseScaling = nil
        }
    }

    // MARK: - Keep Awake (IOPMAssertion)

    public func toggleKeepAwake(minutes: Int? = nil) {
        if isKeepAwakeActive {
            disableKeepAwake()
        } else {
            enableKeepAwake(minutes: minutes)
        }
    }

    public func enableKeepAwake(minutes: Int? = nil) {
        disableKeepAwake(notify: false)
        var aid: IOPMAssertionID = 0
        let reason = "NotchForge Keep Awake" as CFString
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &aid
        )
        guard status == kIOReturnSuccess else { return }
        assertionID = aid
        isKeepAwakeActive = true

        if let mins = minutes, mins > 0 {
            keepAwakeEndDate = Date().addingTimeInterval(TimeInterval(mins * 60))
            keepAwakeRemainingLabel = "\(mins)m"
            keepAwakeTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                guard let self = self, let end = self.keepAwakeEndDate else { return }
                let rem = end.timeIntervalSinceNow
                if rem <= 0 {
                    self.disableKeepAwake()
                } else {
                    self.keepAwakeRemainingLabel = "\(Int(ceil(rem / 60)))m"
                }
            }
        } else {
            keepAwakeEndDate = nil
            keepAwakeRemainingLabel = AppSettings.shared.t("input.indefinite")
        }

        if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "cup.and.saucer.fill",
                    title: AppSettings.shared.t("input.keep_awake"),
                    subtitle: AppSettings.shared.t("input.keep_awake_on"),
                    accentColor: .orange,
                    duration: 2.2
                )
            )
        }
    }

    public func disableKeepAwake(notify: Bool = true) {
        keepAwakeTimer?.invalidate()
        keepAwakeTimer = nil
        keepAwakeEndDate = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isKeepAwakeActive = false
        keepAwakeRemainingLabel = ""

        if notify && AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "cup.and.saucer",
                    title: AppSettings.shared.t("input.keep_awake"),
                    subtitle: AppSettings.shared.t("input.keep_awake_off"),
                    accentColor: .gray,
                    duration: 2.0
                )
            )
        }
    }

    // MARK: - Mouse Acceleration

    private func applyMouseAcceleration(disabled: Bool) {
        if disabled {
            if originalMouseScaling == nil {
                originalMouseScaling = readMouseScaling()
            }
            writeMouseScaling(-1.0)
        } else if let orig = originalMouseScaling {
            writeMouseScaling(orig)
            originalMouseScaling = nil
        }
    }

    private func readMouseScaling() -> Double {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        task.arguments = ["read", "-g", "com.apple.mouse.scaling"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "1.0"
        return Double(str) ?? 1.0
    }

    private func writeMouseScaling(_ value: Double) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        task.arguments = ["write", "-g", "com.apple.mouse.scaling", "-float", String(value)]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
    }

    // MARK: - Shared CGEventTap

    public func installEventTap() {
        removeEventTap()
        guard AXIsProcessTrusted() else { return }

        let mask: CGEventMask =
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon = refcon else {
                return Unmanaged.passUnretained(event)
            }
            let module = Unmanaged<InputModule>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = module.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            return module.handleEvent(type: type, event: event)
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else { return }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        eventTap = nil
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if isPostingSynthetic { return Unmanaged.passUnretained(event) }
        let s = AppSettings.shared

        if type == .scrollWheel {
            // Only modify discrete external mouse wheel events (continuous == 0); leave trackpad untouched.
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            if !isContinuous {
                var deltaY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
                let deltaX = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
                if s.invertMouseScroll {
                    deltaY = -deltaY
                    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(deltaY))
                    let ptY = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
                    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -ptY)
                    let fixedY = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
                    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedY)
                }
                if s.smoothMouseScroll && (abs(deltaY) > 0 || abs(deltaX) > 0) {
                    enqueueSmoothScroll(deltaY: deltaY * 14.0, deltaX: deltaX * 14.0)
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .otherMouseDown {
            let buttonNum = event.getIntegerValueField(.mouseEventButtonNumber)
            if buttonNum == 3 && s.sideButton3Action != .none {
                DispatchQueue.main.async { self.executeSideButton(s.sideButton3Action) }
                return nil
            }
            if buttonNum == 4 && s.sideButton4Action != .none {
                DispatchQueue.main.async { self.executeSideButton(s.sideButton4Action) }
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown && s.snippetsEnabled && !s.textSnippets.isEmpty {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 51 { // backspace
                snippetMatcher.backspace()
                return Unmanaged.passUnretained(event)
            }
            if keyCode == 36 || keyCode == 53 || keyCode == 48 { // return / esc / tab
                snippetMatcher.reset()
                return Unmanaged.passUnretained(event)
            }
            let flags = event.flags
            if flags.contains(.maskCommand) || flags.contains(.maskControl) {
                snippetMatcher.reset()
                return Unmanaged.passUnretained(event)
            }

            var length: Int = 0
            var chars = [UniChar](repeating: 0, count: 4)
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
            if length > 0 {
                let text = String(utf16CodeUnits: chars, count: length)
                let locale = Locale(identifier: s.language == .tr ? "tr_TR" : "en_US")
                if let match = snippetMatcher.append(text, snippets: s.textSnippets, locale: locale) {
                    DispatchQueue.main.async {
                        self.expandSnippet(match)
                    }
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }

    private func enqueueSmoothScroll(deltaY: Double, deltaX: Double = 0) {
        smoothVelocityY += deltaY
        smoothVelocityX += deltaX
        guard smoothTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let stepY = self.smoothVelocityY * 0.24
            let stepX = self.smoothVelocityX * 0.24
            self.smoothVelocityY -= stepY
            self.smoothVelocityX -= stepX

            if abs(self.smoothVelocityY) < 0.35 && abs(stepY) < 0.35 &&
               abs(self.smoothVelocityX) < 0.35 && abs(stepX) < 0.35 {
                self.smoothVelocityY = 0
                self.smoothVelocityX = 0
                t.invalidate()
                self.smoothTimer = nil
                return
            }

            self.isPostingSynthetic = true
            if let ev = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: Int32(stepY.rounded()),
                wheel2: Int32(stepX.rounded()),
                wheel3: 0
            ) {
                ev.post(tap: .cghidEventTap)
            }
            self.isPostingSynthetic = false
        }
        RunLoop.main.add(timer, forMode: .common)
        smoothTimer = timer
    }

    private func executeSideButton(_ action: SideButtonAction) {
        switch action {
        case .none: break
        case .toggleIsland:
            ModuleManager.shared.dynamicIslandModule?.toggleExpanded()
        case .micMute:
            AudioModule.shared.toggleMicMute()
        case .playPause:
            NowPlayingService.shared.playPause()
        case .missionControl:
            let mcURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            NSWorkspace.shared.openApplication(at: mcURL, configuration: NSWorkspace.OpenConfiguration())
        case .back:
            postKeyCombo(keyCode: 33, flags: .maskCommand) // Cmd+[
        case .forward:
            postKeyCombo(keyCode: 30, flags: .maskCommand) // Cmd+]
        }
    }

    private func expandSnippet(_ match: SnippetMatch) {
        isPostingSynthetic = true
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.isPostingSynthetic = false
            }
        }

        // Delete trigger characters
        for _ in 0..<match.deleteCount {
            if let down = CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: true),
               let up = CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: false) {
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }

        // Preserve previous clipboard, paste replacement, restore
        let pb = NSPasteboard.general
        let previous = pb.string(forType: .string)
        pb.clearContents()
        pb.setString(match.expandedText, forType: .string)
        postKeyCombo(keyCode: 9, flags: .maskCommand) // Cmd+V

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if let previous = previous {
                pb.clearContents()
                pb.setString(previous, forType: .string)
            }
        }
    }

    private func postKeyCombo(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
        else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
