import Foundation
import AppKit
import Vision
import Combine
import NotchForgeCore

public final class CaptureModule: ObservableObject, ToolkitModule {
    public static let shared = CaptureModule()

    public let id: ToolkitModuleID = .capture
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var lastOCRText: String = ""

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
    }

    public func captureArea() {
        runScreenshot(args: ["-i"])
    }

    public func captureWindow() {
        runScreenshot(args: ["-i", "-w"])
    }

    public func captureFullscreen() {
        runScreenshot(args: [])
    }

    public func captureOCR() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("notchforge_ocr_\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.runScreenCaptureCLI(args: ["-i", tempURL.path])
            guard ok, FileManager.default.fileExists(atPath: tempURL.path) else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }
            defer { try? FileManager.default.removeItem(at: tempURL) }

            let text = self.recognizeText(at: tempURL)
            DispatchQueue.main.async {
                if let text = text, !text.isEmpty {
                    self.lastOCRText = text
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                        IslandState.shared.postHUD(
                            IslandHUDNotification(
                                symbolName: "text.viewfinder",
                                title: AppSettings.shared.t("cap.ocr_done"),
                                subtitle: String(text.prefix(48)),
                                accentColor: .blue,
                                duration: 3.0
                            )
                        )
                    }
                } else if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                    IslandState.shared.postHUD(
                        IslandHUDNotification(
                            symbolName: "text.viewfinder",
                            title: AppSettings.shared.t("cap.ocr_empty"),
                            accentColor: .orange,
                            duration: 2.0
                        )
                    )
                }
            }
        }
    }

    private func runScreenshot(args: [String]) {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("notchforge_cap_\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.runScreenCaptureCLI(args: args + [tempURL.path])
            guard ok, FileManager.default.fileExists(atPath: tempURL.path),
                  let image = NSImage(contentsOf: tempURL)
            else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }

            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])

                if AppSettings.shared.captureSendToShelf {
                    SharedShelfStore.shared.addImage(image, title: "Capture")
                }

                if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                    IslandState.shared.postHUD(
                        IslandHUDNotification(
                            symbolName: "camera.viewfinder",
                            title: AppSettings.shared.t("app.copied"),
                            subtitle: AppSettings.shared.captureSendToShelf ? AppSettings.shared.t("island.tab.shelf") : nil,
                            accentColor: .cyan,
                            duration: 2.2
                        )
                    )
                }
            }
            try? FileManager.default.removeItem(at: tempURL)
        }
    }

    private func runScreenCaptureCLI(args: [String]) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private func recognizeText(at imageURL: URL) -> String? {
        guard let nsImage = NSImage(contentsOf: imageURL),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["tr-TR", "en-US"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            let lines = observations.compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}
