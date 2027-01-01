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
