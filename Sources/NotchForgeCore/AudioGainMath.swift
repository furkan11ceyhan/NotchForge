import Foundation

public enum AudioGainMath {
    public static let minVolume: Double = 0.0
    public static let maxVolume: Double = 2.0

    public static func clampVolume(_ value: Double) -> Double {
        max(minVolume, min(maxVolume, value))
    }

    public static func effectiveGain(volume: Double, isMuted: Bool) -> Float {
        let clamped = clampVolume(volume)
        if isMuted || clamped <= 0.001 {
            return 0.0
        }
        return Float(clamped)
    }

    public static func needsProcessTap(volume: Double, isMuted: Bool) -> Bool {
        if isMuted {
            return true
        }
        return abs(clampVolume(volume) - 1.0) > 0.005
    }

    public static func applyGain(_ sample: Float, gain: Float) -> Float {
        if gain <= 0.0 {
            return 0.0
        }
        let scaled = sample * gain
        if gain <= 1.0 {
            return max(-1.0, min(1.0, scaled))
        }
        return tanhf(scaled)
    }

    public static func tapInputBufferIndex(inputBufferCount: Int) -> Int? {
        inputBufferCount > 0 ? inputBufferCount - 1 : nil
    }

    public static func tapBufferIndex(bufferChannelCounts: [Int], tapChannels: Int) -> Int? {
        if tapChannels > 0 {
            for index in stride(from: bufferChannelCounts.count - 1, through: 0, by: -1) {
                if bufferChannelCounts[index] == tapChannels {
                    return index
                }
            }
        }
        if bufferChannelCounts.count == 1 && bufferChannelCounts[0] > 0 {
            return 0
        }
        return nil
    }

    public static func resolveRegularAppOwnerPID(
        pid: pid_t,
        responsiblePID: pid_t,
        isRegularApp: (pid_t) -> Bool,
        parentPID: (pid_t) -> pid_t
    ) -> pid_t? {
        if pid > 0 && isRegularApp(pid) {
            return pid
        }
        if responsiblePID > 0 && responsiblePID != pid && isRegularApp(responsiblePID) {
            return responsiblePID
        }
        var visited = Set<pid_t>()
        if pid > 0 { visited.insert(pid) }
        var current = responsiblePID > 0 ? responsiblePID : pid
        for _ in 0..<16 {
            let parent = parentPID(current)
            if parent <= 1 || visited.contains(parent) {
                break
            }
            if isRegularApp(parent) {
                return parent
            }
            visited.insert(parent)
            current = parent
        }
        return nil
    }

    public static func isLikelySilentPermissionBlock(
        isAppPlaying: Bool,
        callbackCount: Int,
        maxPeakSample: Float
    ) -> Bool {
        isAppPlaying && callbackCount >= 30 && maxPeakSample < 1e-6
    }

    public static func processMatchesApp(
        processBundleID: String,
        processPID: pid_t,
        appBundleID: String,
        appPID: pid_t
    ) -> Bool {
        if appPID > 0 && processPID == appPID {
            return true
        }
        let pb = processBundleID.lowercased()
        let ab = appBundleID.lowercased()
        if !pb.isEmpty && !ab.isEmpty {
            if pb == ab || pb.hasPrefix(ab + ".") {
                return true
            }
            if ab == "com.apple.safari" && pb.hasPrefix("com.apple.webkit") {
                return true
            }
        }
        return false
    }
}
