import Foundation
import Darwin
import IOKit
import IOKit.ps
import Combine
import SwiftUI
import NotchForgeCore

public struct EnergyAppUsage: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let cpuPercent: Double

    public init(name: String, cpuPercent: Double) {
        self.id = name
        self.name = name
        self.cpuPercent = cpuPercent
    }
}

public struct SystemSnapshot: Equatable {
    public var cpuUsagePercent: Double = 0
    public var gpuUsagePercent: Double? = nil
    public var memoryUsedGB: Double = 0
    public var memoryTotalGB: Double = 0
    public var memoryUsedPercent: Double = 0
    public var hasBattery: Bool = false
    public var batteryPercent: Int = 100
    public var isCharging: Bool = false
    public var isPluggedIn: Bool = false
    public var batteryCycleCount: Int? = nil
    public var batteryHealthPercent: Int? = nil
    public var batteryTemperatureC: Double? = nil
    public var systemPowerWatts: Double? = nil
    public var batteryPowerWatts: Double? = nil
    public var timeRemainingMinutes: Int? = nil
    public var timeToFullMinutes: Int? = nil
    public var topEnergyApps: [EnergyAppUsage] = []
    public var networkDownBytesPerSec: Double = 0
    public var networkUpBytesPerSec: Double = 0
    public var thermalState: ProcessInfo.ThermalState = .nominal

    public init() {}

    public var formattedDownSpeed: String {
        Self.formatRate(networkDownBytesPerSec)
    }

    public var formattedUpSpeed: String {
        Self.formatRate(networkUpBytesPerSec)
    }

    private static func formatRate(_ bps: Double) -> String {
        if bps < 1024 {
            return String(format: "%.0f B/s", bps)
        } else if bps < 1024 * 1024 {
            return String(format: "%.1f KB/s", bps / 1024)
        } else {
            return String(format: "%.2f MB/s", bps / (1024 * 1024))
        }
    }
}

public final class SystemMonitorModule: ObservableObject, ToolkitModule {
    public static let shared = SystemMonitorModule()

    public let id: ToolkitModuleID = .systemMonitor
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var snapshot: SystemSnapshot = SystemSnapshot()
    @Published public private(set) var batteryHistory: [Double] = []
    @Published public private(set) var powerHistory: [Double] = []
    @Published public private(set) var cpuHistory: [Double] = []
    @Published public private(set) var ramHistory: [Double] = []

    private var timer: Timer?
    private var previousCPUTicks: host_cpu_load_info_data_t?
    private var previousNetBytes: (rx: UInt64, tx: UInt64, time: TimeInterval)?
    private var lastChargingState: Bool?
    private var lastPluggedInState: Bool?
    private var lastAlertTime: [String: Date] = [:]
    private var sampleCounter: Int = 0
    private var cachedTopEnergyApps: [EnergyAppUsage] = []
    private let maxHistoryPoints = 36

    private init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        sampleOnce()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.sampleOnce()
        }
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        timer?.invalidate()
        timer = nil
        previousCPUTicks = nil
        previousNetBytes = nil
    }

    @discardableResult
    public func sampleOnce() -> SystemSnapshot {
        var next = SystemSnapshot()
        next.cpuUsagePercent = readCPUUsage()
        next.gpuUsagePercent = readGPUUsage()
        let mem = readMemory()
        next.memoryUsedGB = mem.usedGB
        next.memoryTotalGB = mem.totalGB
        next.memoryUsedPercent = mem.percent
        next.thermalState = ProcessInfo.processInfo.thermalState

        let bat = readBattery()
        next.hasBattery = bat.hasBattery
        next.batteryPercent = bat.percent
        next.isCharging = bat.isCharging
        next.isPluggedIn = bat.isPluggedIn
        next.timeRemainingMinutes = bat.timeRemainingMinutes
        next.timeToFullMinutes = bat.timeToFullMinutes
        next.batteryCycleCount = bat.cycleCount
        next.batteryHealthPercent = bat.healthPercent
        next.batteryTemperatureC = bat.temperatureC
        next.batteryPowerWatts = bat.batteryWatts
        next.systemPowerWatts = bat.systemWatts
        next.topEnergyApps = cachedTopEnergyApps

        sampleCounter += 1
        if isRunning && sampleCounter % 3 == 1 {
            refreshTopEnergyAppsAsync()
        }

        let net = readNetworkRate()
        next.networkDownBytesPerSec = net.down
        next.networkUpBytesPerSec = net.up

        checkTransitionsAndAlerts(next)

        let applyState = {
            self.snapshot = next
            self.appendHistory(next)
        }
        if Thread.isMainThread {
            applyState()
        } else {
            DispatchQueue.main.async(execute: applyState)
        }
        return next
    }

    private func appendHistory(_ snap: SystemSnapshot) {
        func push(_ arr: inout [Double], _ val: Double) {
            arr.append(val)
            if arr.count > maxHistoryPoints {
                arr.removeFirst(arr.count - maxHistoryPoints)
            }
        }
        push(&cpuHistory, snap.cpuUsagePercent)
        push(&ramHistory, snap.memoryUsedPercent)
        if snap.hasBattery {
            push(&batteryHistory, Double(snap.batteryPercent))
        }
        if let watts = snap.systemPowerWatts ?? snap.batteryPowerWatts {
            push(&powerHistory, watts)
        }
    }

    private func refreshTopEnergyAppsAsync() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/bin/ps")
            proc.arguments = ["-axo", "pcpu=,comm="]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard let output = String(data: data, encoding: .utf8) else { return }
                var totals: [String: Double] = [:]
                for line in output.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, let spaceIdx = trimmed.firstIndex(of: " ") else { continue }
                    let cpuStr = String(trimmed[..<spaceIdx]).replacingOccurrences(of: ",", with: ".")
                    let cmdPath = String(trimmed[spaceIdx...]).trimmingCharacters(in: .whitespaces)
                    guard let cpu = Double(cpuStr), cpu > 0.2 else { continue }
                    var name = (cmdPath as NSString).lastPathComponent
                    if name.contains("Helper") {
                        name = name
                            .replacingOccurrences(of: " Helper (Renderer)", with: "")
                            .replacingOccurrences(of: " Helper (GPU)", with: "")
                            .replacingOccurrences(of: " Helper (Plugin)", with: "")
                            .replacingOccurrences(of: " Helper", with: "")
                    }
                    if name == "ps" || name == "kernel_task" { continue }
                    totals[name, default: 0] += cpu
                }
                let top = totals
                    .filter { $0.value >= 2.0 }
                    .sorted { $0.value > $1.value }
                    .prefix(5)
                    .map { EnergyAppUsage(name: $0.key, cpuPercent: $0.value) }
                DispatchQueue.main.async {
                    self?.cachedTopEnergyApps = top
                }
            } catch {}
        }
    }

    private func checkTransitionsAndAlerts(_ next: SystemSnapshot) {
        guard isRunning, AppSettings.shared.isModuleEnabled(.dynamicIsland) else {
            lastChargingState = next.isCharging
            lastPluggedInState = next.isPluggedIn
            return
        }

        // Plugged in / unplugged HUD
        if next.hasBattery, let prevPlugged = lastPluggedInState, prevPlugged != next.isPluggedIn {
            let s = AppSettings.shared
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: next.isPluggedIn ? "bolt.fill" : "battery.75",
                    title: next.isPluggedIn ? s.t("sys.plugged_in") : s.t("sys.on_battery"),
                    subtitle: "\(next.batteryPercent)%",
                    level: Double(next.batteryPercent) / 100.0,
                    accentColor: next.isPluggedIn ? .green : .yellow,
                    duration: 2.6
                )
            )
        }
        lastChargingState = next.isCharging
        lastPluggedInState = next.isPluggedIn

        let s = AppSettings.shared
        if next.cpuUsagePercent >= s.cpuAlertThreshold, canAlert(key: "cpu", cooldown: 60) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "cpu",
                    title: "CPU \(Int(next.cpuUsagePercent))%",
                    subtitle: s.t("module.systemMonitor.name"),
                    level: next.cpuUsagePercent / 100.0,
                    accentColor: .orange,
                    duration: 2.8
                )
            )
        }
        if next.memoryUsedPercent >= s.ramAlertThreshold, canAlert(key: "ram", cooldown: 90) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "memorychip",
                    title: "\(s.t("sys.memory")) \(Int(next.memoryUsedPercent))%",
                    subtitle: String(format: "%.1f / %.0f GB", next.memoryUsedGB, next.memoryTotalGB),
                    level: next.memoryUsedPercent / 100.0,
                    accentColor: .purple,
                    duration: 2.8
                )
            )
        }
        if next.hasBattery && !next.isPluggedIn && Double(next.batteryPercent) <= s.lowBatteryAlertThreshold && canAlert(key: "bat", cooldown: 300) {
            IslandState.shared.postHUD(
                IslandHUDNotification(
                    symbolName: "battery.25",
                    title: "\(s.t("sys.battery")) \(next.batteryPercent)%",
                    subtitle: s.t("sys.on_battery"),
                    level: Double(next.batteryPercent) / 100.0,
                    accentColor: .red,
                    duration: 3.5
                )
            )
        }
    }

    private func canAlert(key: String, cooldown: TimeInterval) -> Bool {
        let now = Date()
        if let last = lastAlertTime[key], now.timeIntervalSince(last) < cooldown {
            return false
        }
        lastAlertTime[key] = now
        return true
    }

    private func readCPUUsage() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        defer { previousCPUTicks = info }
        guard let prev = previousCPUTicks else { return 0 }

        let user = Double(info.cpu_ticks.0 &- prev.cpu_ticks.0)
        let system = Double(info.cpu_ticks.1 &- prev.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- prev.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 &- prev.cpu_ticks.3)
        let total = user + system + idle + nice
        guard total > 0 else { return 0 }
        return max(0, min(100, ((user + system + nice) / total) * 100.0))
    }

    private func readMemory() -> (usedGB: Double, totalGB: Double, percent: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / (1024 * 1024 * 1024)

        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var vm = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &vm) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, totalGB, 0) }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let usedPages = Double(vm.active_count + vm.wire_count + vm.compressor_page_count)
        let usedBytes = usedPages * Double(pageSize)
        let usedGB = min(totalGB, usedBytes / (1024 * 1024 * 1024))
        let pct = totalGB > 0 ? max(0, min(100, (usedGB / totalGB) * 100.0)) : 0
        return (usedGB, totalGB, pct)
    }

    private struct BatteryReading {
        var hasBattery: Bool = false
        var percent: Int = 100
        var isCharging: Bool = false
        var isPluggedIn: Bool = true
        var timeRemainingMinutes: Int? = nil
        var timeToFullMinutes: Int? = nil
        var cycleCount: Int? = nil
        var healthPercent: Int? = nil
        var temperatureC: Double? = nil
        var batteryWatts: Double? = nil
        var systemWatts: Double? = nil
    }

    private func readBattery() -> BatteryReading {
        guard let psInfo = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(psInfo)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty
        else {
            return BatteryReading()
        }

        for src in sources {
            guard let desc = IOPSGetPowerSourceDescription(psInfo, src)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey] as? String
            if type == kIOPSInternalBatteryType {
                let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
                let maxCap = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
                let percent = max(0, min(100, Int((Double(current) / Double(maxCap)) * 100)))
                let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                let powerState = desc[kIOPSPowerSourceStateKey] as? String
                let isPlugged = powerState == kIOPSACPowerValue
                let timeEmpty = desc[kIOPSTimeToEmptyKey] as? Int
                let timeFull = desc[kIOPSTimeToFullChargeKey] as? Int

                let smart = readSmartBatteryDetails()
                let resolvedEmpty = (timeEmpty != nil && timeEmpty! > 0 && timeEmpty! < 2000) ? timeEmpty : smart.avgTimeToEmpty
                let resolvedFull = (timeFull != nil && timeFull! > 0 && timeFull! < 2000) ? timeFull : nil

                return BatteryReading(
                    hasBattery: true,
                    percent: percent,
                    isCharging: isCharging,
                    isPluggedIn: isPlugged,
                    timeRemainingMinutes: resolvedEmpty,
                    timeToFullMinutes: resolvedFull,
                    cycleCount: smart.cycleCount,
                    healthPercent: smart.healthPercent,
                    temperatureC: smart.temperatureC,
                    batteryWatts: smart.batteryWatts,
                    systemWatts: smart.systemWatts
                )
            }
        }
        return BatteryReading()
    }

    private struct SmartBatteryDetails {
        var cycleCount: Int?
        var healthPercent: Int?
        var temperatureC: Double?
        var batteryWatts: Double?
        var systemWatts: Double?
        var avgTimeToEmpty: Int?
    }

    private func readSmartBatteryDetails() -> SmartBatteryDetails {
        var details = SmartBatteryDetails()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return details }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any]
        else { return details }

        details.cycleCount = (props["CycleCount"] as? NSNumber)?.intValue

        let batteryData = props["BatteryData"] as? [String: Any]
        let rawMaxCap = (props["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? (props["NominalChargeCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["FullChargeCapacity"] as? NSNumber)?.doubleValue
        let designCap = (props["DesignCapacity"] as? NSNumber)?.doubleValue
            ?? (batteryData?["DesignCapacity"] as? NSNumber)?.doubleValue
        if let rawMax = rawMaxCap, let design = designCap, design > 0 {
            let pct = Int(round((rawMax / design) * 100.0))
            if pct >= 20 && pct <= 115 {
                details.healthPercent = min(100, pct)
            }
        }

        if let rawTemp = (props["Temperature"] as? NSNumber)?.intValue
            ?? (props["VirtualTemperature"] as? NSNumber)?.intValue
            ?? (batteryData?["Temperature"] as? NSNumber)?.intValue {
            details.temperatureC = BatteryTelemetryMath.celsius(fromSmartBatteryRaw: rawTemp)
        }

        let voltageMV = (props["Voltage"] as? NSNumber)?.intValue
        let ampMA = (props["InstantAmperage"] as? NSNumber)?.intValue
            ?? (props["Amperage"] as? NSNumber)?.intValue
        if let v = voltageMV, let a = ampMA {
            details.batteryWatts = BatteryTelemetryMath.watts(voltageMV: v, amperageMA: a)
        }

        if let telemetry = props["PowerTelemetryData"] as? [String: Any] {
            if let sysLoadMW = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, sysLoadMW > 0 {
                details.systemWatts = sysLoadMW / 1000.0
            } else if let sysPowerMW = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, sysPowerMW > 0 {
                details.systemWatts = sysPowerMW / 1000.0
            }
            if details.batteryWatts == nil,
               let batMW = (telemetry["BatteryPower"] as? NSNumber)?.doubleValue {
                details.batteryWatts = abs(batMW) / 1000.0
            }
        }
        if details.systemWatts == nil {
            details.systemWatts = details.batteryWatts
        }

        if let avgEmpty = (props["AvgTimeToEmpty"] as? NSNumber)?.intValue, avgEmpty > 0 && avgEmpty < 2000 {
            details.avgTimeToEmpty = avgEmpty
        }

        return details
    }

    private func readGPUUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any],
               let stats = props["PerformanceStatistics"] as? [String: Any] {
                if let util = stats["Device Utilization %"] as? NSNumber {
                    return max(0, min(100, util.doubleValue))
                }
                if let util = stats["Renderer Utilization %"] as? NSNumber {
                    return max(0, min(100, util.doubleValue))
                }
            }
            service = IOIteratorNext(iterator)
        }
        return nil
    }

    private func readNetworkRate() -> (down: Double, up: Double) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return (0, 0)
        }
        defer { freeifaddrs(ifaddrPtr) }

        var rx: UInt64 = 0
        var tx: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let ptr = cursor {
            let name = String(cString: ptr.pointee.ifa_name)
            if name.hasPrefix("en") || name.hasPrefix("bridge"),
               let addr = ptr.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let data = ptr.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                rx &+= UInt64(data.pointee.ifi_ibytes)
                tx &+= UInt64(data.pointee.ifi_obytes)
            }
            cursor = ptr.pointee.ifa_next
        }

        let now = ProcessInfo.processInfo.systemUptime
        defer { previousNetBytes = (rx, tx, now) }
        guard let prev = previousNetBytes else { return (0, 0) }
        let dt = now - prev.time
        guard dt > 0.1 else { return (0, 0) }
        let down = rx >= prev.rx ? Double(rx - prev.rx) / dt : 0
        let up = tx >= prev.tx ? Double(tx - prev.tx) / dt : 0
        return (down, up)
    }

    public func menuBarSummary() -> String {
        let s = AppSettings.shared
        var parts: [String] = []
        if s.menuBarShowCPU {
            parts.append(String(format: "C %2d%%", max(0, min(100, Int(snapshot.cpuUsagePercent)))))
        }
        if s.menuBarShowRAM {
            parts.append(String(format: "R %2d%%", max(0, min(100, Int(snapshot.memoryUsedPercent)))))
        }
        if s.menuBarShowBattery && snapshot.hasBattery {
            parts.append(String(format: "%3d%%", max(0, min(100, snapshot.batteryPercent))))
        }
        if s.menuBarShowNetwork {
            parts.append("↓\(Self.formatCompactRate(snapshot.networkDownBytesPerSec))")
        }
        return parts.joined(separator: " ")
    }

    public func menuBarMaxTemplate() -> String {
        let s = AppSettings.shared
        var parts: [String] = []
        if s.menuBarShowCPU {
            parts.append("C 100%")
        }
        if s.menuBarShowRAM {
            parts.append("R 100%")
        }
        if s.menuBarShowBattery && snapshot.hasBattery {
            parts.append("100%")
        }
        if s.menuBarShowNetwork {
            parts.append("↓999.9 KB/s")
        }
        return parts.joined(separator: " ")
    }

    private static func formatCompactRate(_ bps: Double) -> String {
        let kb = bps / 1024.0
        if kb < 1000.0 {
            return String(format: "%5.1f KB/s", max(0, kb))
        }
        let mb = kb / 1024.0
        return String(format: "%5.1f MB/s", max(0, mb))
    }
}
