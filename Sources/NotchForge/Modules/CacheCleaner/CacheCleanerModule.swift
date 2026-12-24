import Foundation
import Darwin
import Combine
import SwiftUI
import NotchForgeCore

public struct MemoryCacheBreakdown: Equatable {
    public var activeGB: Double = 0
    public var wiredGB: Double = 0
    public var compressedGB: Double = 0
    public var cachedFilesGB: Double = 0
    public var purgeableGB: Double = 0
    public var freeGB: Double = 0
    public var totalGB: Double = 0

    public init() {}
}

public struct CacheCategoryStatus: Identifiable, Equatable {
    public let id: CacheCategoryID
    public var bytes: Int64
    public var itemCount: Int
    public var isSelected: Bool

    public init(id: CacheCategoryID, bytes: Int64 = 0, itemCount: Int = 0, isSelected: Bool? = nil) {
        self.id = id
        self.bytes = bytes
        self.itemCount = itemCount
        self.isSelected = isSelected ?? id.defaultSelected
    }
}

public final class CacheCleanerModule: ObservableObject, ToolkitModule {
    public static let shared = CacheCleanerModule()

    public let id: ToolkitModuleID = .cacheCleaner
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var memoryBreakdown: MemoryCacheBreakdown = MemoryCacheBreakdown()
    @Published public var categories: [CacheCategoryStatus] = CacheCategoryID.allCases.map { CacheCategoryStatus(id: $0) }
    @Published public private(set) var isScanning: Bool = false
    @Published public private(set) var isCleaning: Bool = false
    @Published public private(set) var isFlushingRAM: Bool = false
    @Published public private(set) var lastResultMessage: String? = nil

    private let workQueue = DispatchQueue(label: "com.notchforge.cachecleaner", qos: .utility)

    private init() {}

    public var totalSelectedBytes: Int64 {
        categories.filter(\.isSelected).reduce(0) { $0 + $1.bytes }
    }

    public var totalScannedBytes: Int64 {
        categories.reduce(0) { $0 + $1.bytes }
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        refreshMemoryBreakdown()
        scanAllCaches()
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
    }

    public func toggleCategory(_ id: CacheCategoryID) {
        guard let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[idx].isSelected.toggle()
    }

    public func setCategory(_ id: CacheCategoryID, selected: Bool) {
        guard let idx = categories.firstIndex(where: { $0.id == id }) else { return }
        categories[idx].isSelected = selected
    }

    @discardableResult
    public func refreshMemoryBreakdown() -> MemoryCacheBreakdown {
        let breakdown = Self.readMemoryBreakdown()
        if Thread.isMainThread {
            self.memoryBreakdown = breakdown
        } else {
            DispatchQueue.main.async {
                self.memoryBreakdown = breakdown
            }
        }
        return breakdown
    }

    public func scanAllCaches() {
        guard !isScanning && !isCleaning else { return }
        DispatchQueue.main.async {
            self.isScanning = true
        }

        workQueue.async { [weak self] in
            guard let self = self else { return }
            var results: [CacheCategoryID: CacheScanResult] = [:]
            for cat in CacheCategoryID.allCases {
                results[cat] = self.scanCategory(cat)
            }
            let mem = Self.readMemoryBreakdown()
            DispatchQueue.main.async {
                self.memoryBreakdown = mem
                for idx in self.categories.indices {
                    let id = self.categories[idx].id
                    if let res = results[id] {
                        self.categories[idx].bytes = res.bytes
                        self.categories[idx].itemCount = res.itemCount
                    }
                }
                self.isScanning = false
            }
        }
    }

    public func cleanSelectedCaches() {
        let selected = categories.filter(\.isSelected).map(\.id)
        let s = AppSettings.shared
        guard !selected.isEmpty else {
            lastResultMessage = s.t("clean.nothing_selected")
            return
        }
        guard !isCleaning else { return }

        DispatchQueue.main.async {
            self.isCleaning = true
            self.lastResultMessage = nil
        }

        workQueue.async { [weak self] in
            guard let self = self else { return }
            var totalFreed: Int64 = 0
            var totalDeleted = 0

            for cat in selected {
                let res = self.cleanCategory(cat)
                totalFreed += res.freedBytes
                totalDeleted += res.deletedCount
            }

            // Re-scan updated sizes after cleaning.
            var refreshed: [CacheCategoryID: CacheScanResult] = [:]
            for cat in CacheCategoryID.allCases {
                refreshed[cat] = self.scanCategory(cat)
            }

            let formatted = CacheCleanerEngine.formatBytes(totalFreed)
            let msg = "\(formatted) \(AppSettings.shared.t("clean.freed")) (\(totalDeleted))"

            DispatchQueue.main.async {
                for idx in self.categories.indices {
                    let id = self.categories[idx].id
                    if let res = refreshed[id] {
                        self.categories[idx].bytes = res.bytes
                        self.categories[idx].itemCount = res.itemCount
                    }
                }
                self.isCleaning = false
                self.lastResultMessage = msg
                if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                    IslandState.shared.postHUD(
                        IslandHUDNotification(
                            symbolName: "sparkles",
                            title: msg,
                            subtitle: AppSettings.shared.t("clean.disk_title"),
                            accentColor: .green,
                            duration: 3.0
                        )
                    )
                }
            }
        }
    }

    public func flushRAMCache(includeDNS: Bool = false) {
        guard !isFlushingRAM else { return }
        DispatchQueue.main.async {
            self.isFlushingRAM = true
            self.lastResultMessage = nil
        }

        let shellCmd = includeDNS
            ? "/usr/sbin/purge && /usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
            : "/usr/sbin/purge"
        let appleScriptSource = "do shell script \"\(shellCmd)\" with administrator privileges"

        workQueue.async { [weak self] in
            guard let self = self else { return }
            let before = Self.readMemoryBreakdown()

            var errorDict: NSDictionary?
            let script = NSAppleScript(source: appleScriptSource)
            _ = script?.executeAndReturnError(&errorDict)

            if let errorDict = errorDict {
                let code = (errorDict[NSAppleScript.errorNumber] as? Int) ?? 0
                let message = code == -128
                    ? AppSettings.shared.t("clean.cancelled")
                    : ((errorDict[NSAppleScript.errorMessage] as? String) ?? AppSettings.shared.t("clean.cancelled"))
                DispatchQueue.main.async {
                    self.isFlushingRAM = false
                    self.lastResultMessage = message
                    if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                        IslandState.shared.postHUD(
                            IslandHUDNotification(
                                symbolName: "xmark.circle",
                                title: message,
                                accentColor: .orange,
                                duration: 2.2
                            )
                        )
                    }
                }
                return
            }

            // Allow macOS VM subsystem a moment to reclaim cached/purgeable pages.
            Thread.sleep(forTimeInterval: 0.45)
            let after = Self.readMemoryBreakdown()
            let deltaGB = max(0, before.cachedFilesGB - after.cachedFilesGB)
            let deltaBytes = Int64(deltaGB * 1024 * 1024 * 1024)
            let baseTitle = includeDNS
                ? AppSettings.shared.t("clean.dns_done")
                : AppSettings.shared.t("clean.ram_done")
            let subtitle = deltaBytes > 10 * 1024 * 1024
                ? "\(CacheCleanerEngine.formatBytes(deltaBytes)) \(AppSettings.shared.t("clean.freed"))"
                : nil
            let summary = subtitle != nil ? "\(baseTitle) · \(subtitle!)" : baseTitle

            DispatchQueue.main.async {
                self.memoryBreakdown = after
                self.isFlushingRAM = false
                self.lastResultMessage = summary
                if AppSettings.shared.isModuleEnabled(.systemMonitor) {
                    SystemMonitorModule.shared.sampleOnce()
                }
                if AppSettings.shared.isModuleEnabled(.dynamicIsland) {
                    IslandState.shared.postHUD(
                        IslandHUDNotification(
                            symbolName: "memorychip.fill",
                            title: baseTitle,
                            subtitle: subtitle,
                            accentColor: .mint,
                            duration: 3.0
                        )
                    )
                }
            }
        }
    }

    // MARK: - Target Directories

    private struct DirectoryTarget {
        let url: URL
        let excludeNames: Set<String>
        let minAgeSeconds: TimeInterval?
    }

    private func targets(for category: CacheCategoryID) -> [DirectoryTarget] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let caches = home.appendingPathComponent("Library/Caches")

        switch category {
        case .userAppCaches:
            let excludes = CacheCleanerEngine.browserCacheFolderNames
                .union(CacheCleanerEngine.devCacheNamesInLibraryCaches)
            return [DirectoryTarget(url: caches, excludeNames: excludes, minAgeSeconds: nil)]

        case .browserCaches:
            let subpaths = [
                "com.apple.Safari",
                "Google/Chrome",
                "BraveSoftware/Brave-Browser",
                "company.thebrowser.Browser",
                "Firefox/Profiles",
                "Microsoft Edge"
            ]
            return subpaths.map {
                DirectoryTarget(url: caches.appendingPathComponent($0), excludeNames: [], minAgeSeconds: nil)
            }

        case .userLogs:
            return [DirectoryTarget(url: home.appendingPathComponent("Library/Logs"), excludeNames: [], minAgeSeconds: nil)]

        case .devCaches:
            return [
                DirectoryTarget(url: home.appendingPathComponent("Library/Developer/Xcode/DerivedData"), excludeNames: [], minAgeSeconds: nil),
                DirectoryTarget(url: caches.appendingPathComponent("org.swift.swiftpm"), excludeNames: [], minAgeSeconds: nil),
                DirectoryTarget(url: caches.appendingPathComponent("Homebrew"), excludeNames: [], minAgeSeconds: nil),
                DirectoryTarget(url: home.appendingPathComponent(".npm/_cacache"), excludeNames: [], minAgeSeconds: nil),
                DirectoryTarget(url: caches.appendingPathComponent("pip"), excludeNames: [], minAgeSeconds: nil)
            ]

        case .tempFiles:
            return [DirectoryTarget(url: URL(fileURLWithPath: NSTemporaryDirectory()), excludeNames: [], minAgeSeconds: 600)]
        }
    }

    private func scanCategory(_ category: CacheCategoryID) -> CacheScanResult {
        var bytes: Int64 = 0
        var count = 0
        for target in targets(for: category) {
            let res = CacheCleanerEngine.scanDirectory(
                at: target.url,
                excludeNames: target.excludeNames,
                minAgeSeconds: target.minAgeSeconds
            )
            bytes += res.bytes
            count += res.itemCount
        }
        return CacheScanResult(bytes: bytes, itemCount: count)
    }

    private func cleanCategory(_ category: CacheCategoryID) -> CacheCleanResult {
        var freed: Int64 = 0
        var deleted = 0
        var skipped = 0
        for target in targets(for: category) {
            let res = CacheCleanerEngine.cleanDirectoryContents(
                at: target.url,
                excludeNames: target.excludeNames,
                minAgeSeconds: target.minAgeSeconds
            )
            freed += res.freedBytes
            deleted += res.deletedCount
            skipped += res.skippedCount
        }
        return CacheCleanResult(freedBytes: freed, deletedCount: deleted, skippedCount: skipped)
    }

    // MARK: - Mach VM Memory Breakdown

    public static func readMemoryBreakdown() -> MemoryCacheBreakdown {
        var info = MemoryCacheBreakdown()
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        info.totalGB = totalBytes / (1024 * 1024 * 1024)

        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var vm = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return info }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let pageGB = Double(pageSize) / (1024 * 1024 * 1024)

        info.activeGB = Double(vm.active_count) * pageGB
        info.wiredGB = Double(vm.wire_count) * pageGB
        info.compressedGB = Double(vm.compressor_page_count) * pageGB
        info.cachedFilesGB = Double(vm.external_page_count) * pageGB
        info.purgeableGB = Double(vm.purgeable_count) * pageGB
        info.freeGB = Double(vm.free_count + vm.speculative_count) * pageGB
        return info
    }
}
