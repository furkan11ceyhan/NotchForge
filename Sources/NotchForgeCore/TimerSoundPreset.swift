import Foundation

public enum TimerSoundPreset: String, CaseIterable, Codable, Identifiable {
    case pomodoroBell
    case zenChime
    case digitalAlarm
    case crystalArpeggio
    case systemGlass
    case systemHero
    case systemPing
    case systemSubmarine
    case systemTink

    public var id: String { rawValue }

    public var systemSoundFileName: String? {
        switch self {
        case .pomodoroBell, .zenChime, .digitalAlarm, .crystalArpeggio:
            return nil
        case .systemGlass:
            return "Glass"
        case .systemHero:
            return "Hero"
        case .systemPing:
            return "Ping"
        case .systemSubmarine:
            return "Submarine"
        case .systemTink:
            return "Tink"
        }
    }

    public var labelKey: String {
        "timer.sound.\(rawValue)"
    }
}

public enum TimerSoundSynthesizer {
    public static func clampVolume(_ value: Double) -> Double {
        max(0.0, min(1.0, value))
    }

    public static func clampRepeatCount(_ count: Int) -> Int {
        max(1, min(5, count))
    }

    public static func synthesizeWAV(preset: TimerSoundPreset, sampleRate: Int = 44100) -> Data? {
        guard preset.systemSoundFileName == nil, sampleRate > 0 else {
            return nil
        }

        let sr = Double(sampleRate)
        let samples: [Double]

        switch preset {
        case .pomodoroBell:
            samples = renderPomodoroBell(sampleRate: sr)
        case .zenChime:
            samples = renderZenChime(sampleRate: sr)
        case .digitalAlarm:
            samples = renderDigitalAlarm(sampleRate: sr)
        case .crystalArpeggio:
            samples = renderCrystalArpeggio(sampleRate: sr)
        default:
            return nil
        }

        return encodeMono16BitWAV(samples: samples, sampleRate: sampleRate)
    }

    private static func renderPomodoroBell(sampleRate: Double) -> [Double] {
        let duration = 1.25
        let count = Int(duration * sampleRate)
        var buffer = [Double](repeating: 0.0, count: count)
        let partials: [(freq: Double, amp: Double, decay: Double)] = [
            (880.0, 0.55, 2.8),
            (1760.0, 0.28, 4.2),
            (2637.02, 0.16, 6.0),
            (3520.0, 0.10, 8.2)
        ]
        let attack = 0.005
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let attackEnv = t < attack ? (t / attack) : 1.0
            var val = 0.0
            for p in partials {
                val += p.amp * sin(2.0 * Double.pi * p.freq * t) * exp(-p.decay * t)
            }
            buffer[i] = val * attackEnv
        }
        return normalize(buffer, targetPeak: 0.85)
    }

    private static func renderZenChime(sampleRate: Double) -> [Double] {
        let duration = 1.4
        let count = Int(duration * sampleRate)
        var buffer = [Double](repeating: 0.0, count: count)
        let notes: [(freq: Double, start: Double, amp: Double, decay: Double)] = [
            (523.25, 0.00, 0.55, 2.6), // C5
            (659.25, 0.18, 0.50, 2.9), // E5
            (783.99, 0.36, 0.60, 2.5)  // G5
        ]
        let attack = 0.012
        for note in notes {
            let startIdx = Int(note.start * sampleRate)
            for i in startIdx..<count {
                let dt = Double(i - startIdx) / sampleRate
                let attackEnv = dt < attack ? (dt / attack) : 1.0
                let env = attackEnv * exp(-note.decay * dt)
                let fundamental = sin(2.0 * Double.pi * note.freq * dt)
                let overtone = 0.18 * sin(2.0 * Double.pi * note.freq * 2.0 * dt) * exp(-2.0 * dt)
                buffer[i] += note.amp * (fundamental + overtone) * env
            }
        }
        return normalize(buffer, targetPeak: 0.85)
    }

    private static func renderDigitalAlarm(sampleRate: Double) -> [Double] {
        let pulseDuration = 0.11
        let gapDuration = 0.08
        let pulseCount = 3
        let totalDuration = Double(pulseCount) * pulseDuration + Double(pulseCount - 1) * gapDuration + 0.04
        let count = Int(totalDuration * sampleRate)
        var buffer = [Double](repeating: 0.0, count: count)
        let ramp = 0.006

        for p in 0..<pulseCount {
            let startTime = Double(p) * (pulseDuration + gapDuration)
            let startIdx = Int(startTime * sampleRate)
            let endIdx = min(count, Int((startTime + pulseDuration) * sampleRate))
            for i in startIdx..<endIdx {
                let dt = Double(i - startIdx) / sampleRate
                let remaining = pulseDuration - dt
                var env = 1.0
                if dt < ramp {
                    env = dt / ramp
                } else if remaining < ramp {
                    env = max(0.0, remaining / ramp)
                }
                let tone = 0.82 * sin(2.0 * Double.pi * 1046.5 * dt) + 0.18 * sin(2.0 * Double.pi * 2093.0 * dt)
                buffer[i] = tone * env
            }
        }
        return normalize(buffer, targetPeak: 0.85)
    }

    private static func renderCrystalArpeggio(sampleRate: Double) -> [Double] {
        let duration = 1.3
        let count = Int(duration * sampleRate)
        var buffer = [Double](repeating: 0.0, count: count)
        let notes: [(freq: Double, start: Double, amp: Double, decay: Double)] = [
            (523.25, 0.00, 0.50, 4.0), // C5
            (659.25, 0.14, 0.50, 4.0), // E5
            (783.99, 0.28, 0.52, 3.8), // G5
            (1046.50, 0.42, 0.62, 3.0) // C6
        ]
        let attack = 0.006
        for note in notes {
            let startIdx = Int(note.start * sampleRate)
            for i in startIdx..<count {
                let dt = Double(i - startIdx) / sampleRate
                let attackEnv = dt < attack ? (dt / attack) : 1.0
                let env = attackEnv * exp(-note.decay * dt)
                let val = sin(2.0 * Double.pi * note.freq * dt)
                    + 0.22 * sin(2.0 * Double.pi * note.freq * 2.0 * dt) * exp(-3.5 * dt)
                    + 0.08 * sin(2.0 * Double.pi * note.freq * 3.0 * dt) * exp(-6.0 * dt)
                buffer[i] += note.amp * val * env
            }
        }
        return normalize(buffer, targetPeak: 0.85)
    }

    private static func normalize(_ samples: [Double], targetPeak: Double) -> [Double] {
        let peak = samples.reduce(0.0) { max($0, abs($1)) }
        guard peak > 1e-6 else { return samples }
        let scale = targetPeak / peak
        return samples.map { max(-1.0, min(1.0, $0 * scale)) }
    }

    private static func encodeMono16BitWAV(samples: [Double], sampleRate: Int) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample = Int(bitsPerSample / 8)
        let dataSize = UInt32(samples.count * bytesPerSample)
        let riffSize = UInt32(36) + dataSize
        let byteRate = UInt32(sampleRate * Int(numChannels) * bytesPerSample)
        let blockAlign = numChannels * (bitsPerSample / 8)

        var data = Data(capacity: 44 + Int(dataSize))
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLE(&data, riffSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLE(&data, UInt32(16))                       // PCM chunk size
        appendLE(&data, UInt16(1))                        // PCM audio format
        appendLE(&data, numChannels)
        appendLE(&data, UInt32(sampleRate))
        appendLE(&data, byteRate)
        appendLE(&data, blockAlign)
        appendLE(&data, bitsPerSample)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLE(&data, dataSize)

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let intSample = Int16((clamped * Double(Int16.max)).rounded())
            appendLE(&data, intSample)
        }
        return data
    }

    private static func appendLE<T: FixedWidthInteger>(_ data: inout Data, _ value: T) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { bytes in
            data.append(contentsOf: bytes)
        }
    }
}
