import Foundation
import AppKit
import CoreGraphics
import Combine
import NotchForgeCore

public final class ProductivityModule: ObservableObject, ToolkitModule {
    public static let shared = ProductivityModule()

    public let id: ToolkitModuleID = .productivity
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var history: [ClipboardEntry] = []

    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var skipNextChange: Bool = false

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        lastChangeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            self?.pollPasteboard()
        }
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    private func pollPasteboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        if skipNextChange {
            skipNextChange = false
            return
        }

        let types = pb.types?.map(\.rawValue) ?? []
        if ClipboardFilter.shouldIgnore(pasteboardTypes: types) {
            return
        }

        guard let text = pb.string(forType: .string) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var storedText = text
        let kind = ClipboardFilter.classify(trimmed)

        if kind == .url && AppSettings.shared.autoCleanURLs {
            let cleaned = URLCleaner.clean(trimmed)
            if cleaned.removedCount > 0 {
                storedText = cleaned.cleanedURL
                skipNextChange = true
                pb.clearContents()
                pb.setString(cleaned.cleanedURL, forType: .string)
                lastChangeCount = pb.changeCount

                if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                    IslandState.shared.postHUD(
                        IslandHUDNotification(
                            symbolName: "link.badge.plus",
                            title: "\(cleaned.removedCount) \(AppSettings.shared.t("prod.url_cleaned"))",
                            subtitle: URL(string: cleaned.cleanedURL)?.host,
                            accentColor: .cyan,
                            duration: 2.4
                        )
                    )
                }
            }
        }

        let sourceApp = NSWorkspace.shared.frontmostApplication?.localizedName
        let entry = ClipboardEntry(content: storedText, kind: kind, sourceApp: sourceApp)
        let updated = ClipboardFilter.insert(entry, into: history, limit: AppSettings.shared.clipboardLimit)
        DispatchQueue.main.async {
            self.history = updated
        }
    }

    public func copyEntry(_ entry: ClipboardEntry) {
        let pb = NSPasteboard.general
        skipNextChange = true
        pb.clearContents()
        pb.setString(entry.content, forType: .string)
        lastChangeCount = pb.changeCount
    }

    public func togglePin(_ entry: ClipboardEntry) {
        guard let idx = history.firstIndex(where: { $0.id == entry.id }) else { return }
        history[idx].isPinned.toggle()
        history.sort {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.timestamp > $1.timestamp
        }
    }

    public func deleteEntry(_ entry: ClipboardEntry) {
        history.removeAll { $0.id == entry.id }
    }

    public func clearUnpinned() {
        history.removeAll { !$0.isPinned }
    }

    public func pasteAsPlainText() {
        let pb = NSPasteboard.general
        guard let plain = pb.string(forType: .string) else { return }
        skipNextChange = true
        pb.clearContents()
        pb.setString(plain, forType: .string)
        lastChangeCount = pb.changeCount

        if AXIsProcessTrusted() {
            let src = CGEventSource(stateID: .hidSystemState)
            if let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false) {
                down.flags = .maskCommand
                up.flags = .maskCommand
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
        }

        if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "text.alignleft",
                    title: AppSettings.shared.t("prod.plain_done"),
                    accentColor: .mint,
                    duration: 1.8
                )
            )
        }
    }

    public func cleanClipboardURLManually() {
        let pb = NSPasteboard.general
        guard let raw = pb.string(forType: .string) else { return }
        let res = URLCleaner.clean(raw)
        if res.removedCount > 0 {
            skipNextChange = true
            pb.clearContents()
            pb.setString(res.cleanedURL, forType: .string)
            lastChangeCount = pb.changeCount
            if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                IslandState.shared.postHUD(
                    IslandHUDNotification(
                        symbolName: "link.badge.plus",
                        title: "\(res.removedCount) \(AppSettings.shared.t("prod.url_cleaned"))",
                        subtitle: URL(string: res.cleanedURL)?.host,
                        accentColor: .cyan,
                        duration: 2.4
                    )
                )
            }
        } else if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "checkmark.circle",
                    title: AppSettings.shared.t("prod.no_trackers"),
                    accentColor: .gray,
                    duration: 1.8
                )
            )
        }
    }
}
