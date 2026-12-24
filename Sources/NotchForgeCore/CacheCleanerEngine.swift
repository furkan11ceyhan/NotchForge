import Foundation

public enum CacheCategoryID: String, CaseIterable, Codable, Identifiable {
    case userAppCaches
    case browserCaches
    case userLogs
    case devCaches
    case tempFiles

    public var id: String { rawValue }

    public var labelKey: String { "clean.cat.\(rawValue)" }

    public var symbolName: String {
        switch self {
        case .userAppCaches: return "app.badge"
        case .browserCaches: return "globe"
        case .userLogs: return "doc.text.magnifyingglass"
        case .devCaches: return "hammer.fill"
        case .tempFiles: return "clock.arrow.circlepath"
        }
    }

    public var defaultSelected: Bool {
        switch self {
        case .userAppCaches, .browserCaches, .userLogs, .tempFiles:
            return true
        case .devCaches:
            return false
        }
    }
}

public struct CacheScanResult: Equatable {
    public let bytes: Int64
    public let itemCount: Int

    public init(bytes: Int64, itemCount: Int) {
        self.bytes = bytes
        self.itemCount = itemCount
    }
}

public struct CacheCleanResult: Equatable {
    public let freedBytes: Int64
    public let deletedCount: Int
    public let skippedCount: Int

    public init(freedBytes: Int64, deletedCount: Int, skippedCount: Int) {
        self.freedBytes = freedBytes
        self.deletedCount = deletedCount
        self.skippedCount = skippedCount
    }
}

public enum CacheCleanerEngine {
    /// Protected iCloud, account, system, and self-app cache folder names that must never be deleted.
    public static let protectedNames: Set<String> = [
        "com.apple.bird",
        "CloudKit",
        "com.apple.HomeKit",
        "FamilyCircle",
        "com.apple.nsurlsessiond",
        "com.apple.accountsd",
        "com.apple.icloud.fmfd",
        "com.apple.iCloudHelper",
        "com.apple.SafariSafeBrowsing",
        "com.notchforge.app",
        "GeoServices"
    ]

    /// Browser folder names in ~/Library/Caches excluded from `userAppCaches` to avoid double-counting.
    public static let browserCacheFolderNames: Set<String> = [
        "com.apple.Safari",
        "Google",
        "BraveSoftware",
        "Firefox",
        "Mozilla",
        "Microsoft Edge",
        "company.thebrowser.Browser",
        "com.operasoftware.Opera"
    ]

    /// Developer cache folder names located directly inside ~/Library/Caches.
    public static let devCacheNamesInLibraryCaches: Set<String> = [
        "org.swift.swiftpm",
        "Homebrew",
        "pip"
    ]

    /// Absolute path prefixes that must never be deleted under any circumstance.
    private static let forbiddenExactPaths: Set<String> = [
        "/", "/System", "/usr", "/bin", "/sbin", "/Applications", "/Library"
    ]

    public static func isSafeToDelete(url: URL, insideRoot root: URL, skipProtected: Bool = true) -> Bool {
        let fm = FileManager.default
        let stdRoot = root.standardizedFileURL.resolvingSymlinksInPath().path
        let stdTarget = url.standardizedFileURL.path

        guard !stdRoot.isEmpty, stdRoot != "/" else { return false }

        // Reject forbidden system root paths.
        if forbiddenExactPaths.contains(stdTarget) { return false }
        for sysPrefix in ["/System/", "/usr/", "/bin/", "/sbin/", "/Applications/"] {
            if stdTarget.hasPrefix(sysPrefix) { return false }
        }

        // Reject user personal directories.
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
        for personal in ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"] {
            let personalPath = home + "/" + personal
            if stdTarget == personalPath || stdTarget.hasPrefix(personalPath + "/") {
                return false
            }
        }

        // Ensure candidate is strictly inside root (not equal to root, no traversal).
        let requiredPrefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"
        guard stdTarget.hasPrefix(requiredPrefix), stdTarget != stdRoot else { return false }

        // Skip symlinks pointing outside the root directory.
        if let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), vals.isSymbolicLink == true {
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
            if !resolved.hasPrefix(requiredPrefix) {
                return false
            }
        }

        // Skip protected folder/file names.
        if skipProtected {
            let name = url.lastPathComponent
            if protectedNames.contains(name) {
                return false
            }
        }

        return true
    }

    public static func scanDirectory(
        at root: URL,
        excludeNames: Set<String> = [],
        minAgeSeconds: TimeInterval? = nil,
        now: Date = Date()
    ) -> CacheScanResult {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            return CacheScanResult(bytes: 0, itemCount: 0)
        }

        guard let topItems = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return CacheScanResult(bytes: 0, itemCount: 0)
        }

        var totalBytes: Int64 = 0
        var totalCount = 0

        for item in topItems {
            let name = item.lastPathComponent
            if excludeNames.contains(name) || protectedNames.contains(name) { continue }
            guard isSafeToDelete(url: item, insideRoot: root, skipProtected: true) else { continue }

            if let minAge = minAgeSeconds, !isOlderThan(url: item, minAge: minAge, now: now) {
                continue
            }

            let entryBytes = directoryOrFileSize(at: item)
            totalBytes += entryBytes
            totalCount += 1
        }

        return CacheScanResult(bytes: totalBytes, itemCount: totalCount)
    }

    public static func cleanDirectoryContents(
        at root: URL,
        excludeNames: Set<String> = [],
        minAgeSeconds: TimeInterval? = nil,
        now: Date = Date()
    ) -> CacheCleanResult {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            return CacheCleanResult(freedBytes: 0, deletedCount: 0, skippedCount: 0)
        }

        guard let topItems = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return CacheCleanResult(freedBytes: 0, deletedCount: 0, skippedCount: 0)
        }

        var freedBytes: Int64 = 0
        var deletedCount = 0
        var skippedCount = 0

        for item in topItems {
            let name = item.lastPathComponent
            if excludeNames.contains(name) || protectedNames.contains(name) {
                skippedCount += 1
                continue
            }
            guard isSafeToDelete(url: item, insideRoot: root, skipProtected: true) else {
                skippedCount += 1
                continue
            }
            if let minAge = minAgeSeconds, !isOlderThan(url: item, minAge: minAge, now: now) {
                skippedCount += 1
                continue
            }

            let size = directoryOrFileSize(at: item)
            do {
                try fm.removeItem(at: item)
                freedBytes += size
                deletedCount += 1
            } catch {
                skippedCount += 1
            }
        }

        return CacheCleanResult(freedBytes: freedBytes, deletedCount: deletedCount, skippedCount: skippedCount)
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        return ByteCountFormatter.string(fromByteCount: clamped, countStyle: .file)
    }

    private static func isOlderThan(url: URL, minAge: TimeInterval, now: Date) -> Bool {
        guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
              let modified = vals.contentModificationDate
        else { return false }
        return now.timeIntervalSince(modified) >= minAge
    }

    private static func directoryOrFileSize(at url: URL) -> Int64 {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { return 0 }

        if vals.isSymbolicLink == true {
            return 0
        }
        if vals.isRegularFile == true {
            return Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
        }
        guard vals.isDirectory == true,
              let enumerator = fm.enumerator(
                  at: url,
                  includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey],
                  options: [.skipsPackageDescendants]
              )
        else { return 0 }

        var sum: Int64 = 0
        for case let child as URL in enumerator {
            guard let childVals = try? child.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
                  childVals.isSymbolicLink != true,
                  childVals.isRegularFile == true
            else { continue }
            sum += Int64(childVals.totalFileAllocatedSize ?? childVals.fileSize ?? 0)
        }
        return sum
    }
}
