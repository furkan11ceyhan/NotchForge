import Foundation
import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import Combine
import NotchForgeCore

public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    @Published public private(set) var accessibilityGranted: Bool = false
    @Published public private(set) var screenRecordingGranted: Bool = false
    @Published public private(set) var cameraStatus: AVAuthorizationStatus = .notDetermined
    @Published public private(set) var microphoneStatus: AVAuthorizationStatus = .notDetermined

    private var timer: Timer?

    private init() {
        refresh()
    }

    public func startPolling() {
        stopPolling()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    public func refresh() {
        let ax = AXIsProcessTrusted()
        let sr = CGPreflightScreenCaptureAccess()
        let cam = AVCaptureDevice.authorizationStatus(for: .video)
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)

        DispatchQueue.main.async {
            if self.accessibilityGranted != ax { self.accessibilityGranted = ax }
            if self.screenRecordingGranted != sr { self.screenRecordingGranted = sr }
            if self.cameraStatus != cam { self.cameraStatus = cam }
            if self.microphoneStatus != mic { self.microphoneStatus = mic }
        }
    }

    public func isGranted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .accessibility: return accessibilityGranted
        case .screenRecording: return screenRecordingGranted
        case .camera: return cameraStatus == .authorized
        case .microphone: return microphoneStatus == .authorized
        }
    }

    public func request(_ kind: PermissionKind) {
        switch kind {
        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            refresh()
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
            refresh()
        case .camera:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                self?.refresh()
            }
        case .microphone:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                self?.refresh()
            }
        }
    }

    public func openSystemSettings(for kind: PermissionKind) {
        let urlString: String
        switch kind {
        case .accessibility:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .screenRecording:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .camera:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        case .microphone:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        }
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
