import Foundation
import CoreAudio
import AudioToolbox
import os
import NotchForgeCore

@available(macOS 14.2, *)
public final class ProcessAudioTapController {
    public static let shared = ProcessAudioTapController()

    public struct TapDiagnostics: Equatable {
        public let isActive: Bool
        public let callbackCount: Int
        public let maxPeakSample: Float
        public let lastInputPeakSample: Float
        public let lastOutputPeakSample: Float
        public let currentTargetGain: Float
        public let suspectedPermissionDenied: Bool

        public init(
            isActive: Bool,
            callbackCount: Int,
            maxPeakSample: Float,
            lastInputPeakSample: Float = 0,
            lastOutputPeakSample: Float = 0,
            currentTargetGain: Float = 1,
            suspectedPermissionDenied: Bool
        ) {
            self.isActive = isActive
            self.callbackCount = callbackCount
            self.maxPeakSample = maxPeakSample
            self.lastInputPeakSample = lastInputPeakSample
            self.lastOutputPeakSample = lastOutputPeakSample
            self.currentTargetGain = currentTargetGain
            self.suspectedPermissionDenied = suspectedPermissionDenied
        }
    }

    private struct SignalStats {
        var callbacks: Int = 0
        var maxPeak: Float = 0
        var lastInPeak: Float = 0
        var lastOutPeak: Float = 0
    }

    private final class TapSession {
        let bundleID: String
        let appPID: pid_t
        let processObjectIDs: [AudioObjectID]
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let outputDeviceID: AudioDeviceID
        let gainLock: OSAllocatedUnfairLock<Float>
        let signalStatsLock: OSAllocatedUnfairLock<SignalStats>

        init(
            bundleID: String,
            appPID: pid_t,
            processObjectIDs: [AudioObjectID],
            tapID: AudioObjectID,
            aggregateDeviceID: AudioObjectID,
            ioProcID: AudioDeviceIOProcID,
            outputDeviceID: AudioDeviceID,
            gainLock: OSAllocatedUnfairLock<Float>,
            signalStatsLock: OSAllocatedUnfairLock<SignalStats>
        ) {
            self.bundleID = bundleID
            self.appPID = appPID
            self.processObjectIDs = processObjectIDs
            self.tapID = tapID
            self.aggregateDeviceID = aggregateDeviceID
            self.ioProcID = ioProcID
            self.outputDeviceID = outputDeviceID
            self.gainLock = gainLock
            self.signalStatsLock = signalStatsLock
        }
    }

    private let lock = NSLock()
    private var sessions: [String: TapSession] = [:]
    private let everCapturedAudioLock = OSAllocatedUnfairLock<Bool>(initialState: false)

    private init() {}

    public func activeBundleIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(sessions.keys)
    }

    public func diagnostics(for bundleID: String, isAppPlaying: Bool) -> TapDiagnostics {
        lock.lock()
        let session = sessions[bundleID]
        lock.unlock()
        guard let session = session else {
            return TapDiagnostics(isActive: false, callbackCount: 0, maxPeakSample: 0, suspectedPermissionDenied: false)
        }
        let stats = session.signalStatsLock.withLock { $0 }
        let targetGain = session.gainLock.withLock { $0 }
        let everCaptured = everCapturedAudioLock.withLock { $0 }
        let blocked = !everCaptured && AudioGainMath.isLikelySilentPermissionBlock(
            isAppPlaying: isAppPlaying,
            callbackCount: stats.callbacks,
            maxPeakSample: stats.maxPeak
        )
        return TapDiagnostics(
            isActive: true,
            callbackCount: stats.callbacks,
            maxPeakSample: stats.maxPeak,
            lastInputPeakSample: stats.lastInPeak,
            lastOutputPeakSample: stats.lastOutPeak,
            currentTargetGain: targetGain,
            suspectedPermissionDenied: blocked
        )
    }

    public func requestSystemAudioPermissionProbe() {
        var procIDs = matchingProcessObjectIDs(bundleID: "", appPID: ProcessInfo.processInfo.processIdentifier)
        if procIDs.isEmpty {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var size: UInt32 = 0
            if AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
               size > 0 {
                let count = Int(size) / MemoryLayout<AudioObjectID>.size
                var list = [AudioObjectID](repeating: 0, count: count)
                if AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &list) == noErr,
                   let first = list.first {
                    procIDs = [first]
                }
            }
        }
        guard !procIDs.isEmpty else { return }

        let tapDesc = CATapDescription(stereoMixdownOfProcesses: procIDs)
        tapDesc.name = "NotchForge-PermissionProbe"
        tapDesc.isPrivate = true
        tapDesc.isMixdown = true
        tapDesc.muteBehavior = .unmuted

        var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(tapDesc, &tapID)
        if status == noErr && tapID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyProcessTap(tapID)
        }
    }

    @discardableResult
    public func setVolume(
        bundleID: String,
        appPID: pid_t,
        volume: Double,
        isMuted: Bool,
        outputDeviceID: AudioDeviceID,
        syncProcesses: Bool = false
    ) -> (active: Bool, error: String?) {
        if !AudioGainMath.needsProcessTap(volume: volume, isMuted: isMuted) {
            destroyTap(bundleID: bundleID)
            return (false, nil)
        }

        guard outputDeviceID != 0 else {
            return (false, "No default output device")
        }

        let gain = AudioGainMath.effectiveGain(volume: volume, isMuted: isMuted)

        if !syncProcesses {
            lock.lock()
            if let existing = sessions[bundleID], existing.outputDeviceID == outputDeviceID {
                existing.gainLock.withLock { $0 = gain }
                lock.unlock()
                return (true, nil)
            }
            lock.unlock()
        }

        let procIDs = matchingProcessObjectIDs(bundleID: bundleID, appPID: appPID)

        lock.lock()
        if let existing = sessions[bundleID] {
            if procIDs.isEmpty {
                // Keep existing session alive if process list temporarily dropped it, update gain
                existing.gainLock.withLock { $0 = gain }
                lock.unlock()
                return (true, nil)
            }
            if existing.outputDeviceID == outputDeviceID && Set(existing.processObjectIDs) == Set(procIDs) {
                existing.gainLock.withLock { $0 = gain }
                lock.unlock()
                return (true, nil)
            }
            sessions.removeValue(forKey: bundleID)
            lock.unlock()
            teardown(session: existing)
        } else {
            lock.unlock()
        }

        if procIDs.isEmpty {
            return (false, nil)
        }

        switch createSession(
            bundleID: bundleID,
            appPID: appPID,
            processObjectIDs: procIDs,
            outputDeviceID: outputDeviceID,
            initialGain: gain
        ) {
        case .success(let session):
            var oldSession: TapSession?
            lock.lock()
            oldSession = sessions[bundleID]
            sessions[bundleID] = session
            lock.unlock()
            if let old = oldSession {
                teardown(session: old)
            }
            return (true, nil)
        case .failure(let err):
            return (false, err.localizedDescription)
        }
    }

    public func destroyTap(bundleID: String) {
        lock.lock()
        let session = sessions.removeValue(forKey: bundleID)
        lock.unlock()
        if let session = session {
            teardown(session: session)
        }
    }

    public func destroyAll() {
        lock.lock()
        let all = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()
        for session in all {
            teardown(session: session)
        }
    }

    public func handleDefaultOutputChanged(newDeviceID: AudioDeviceID) {
        guard newDeviceID != 0 else { return }

        lock.lock()
        let snapshot = Array(sessions.values).map { session in
            (
                bundleID: session.bundleID,
                appPID: session.appPID,
                gain: session.gainLock.withLock { $0 }
            )
        }
        let oldSessions = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()

        for old in oldSessions {
            teardown(session: old)
        }

        for item in snapshot {
            let procIDs = matchingProcessObjectIDs(bundleID: item.bundleID, appPID: item.appPID)
            guard !procIDs.isEmpty else { continue }
            if case .success(let session) = createSession(
                bundleID: item.bundleID,
                appPID: item.appPID,
                processObjectIDs: procIDs,
                outputDeviceID: newDeviceID,
                initialGain: item.gain
            ) {
                lock.lock()
                sessions[item.bundleID] = session
                lock.unlock()
            }
        }
    }

    private static let teardownQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.notchforge.mixer.teardown"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    private func teardown(session: TapSession) {
        // Stop reading synchronously so mutedWhenTapped immediately hands audio back.
        AudioDeviceStop(session.aggregateDeviceID, session.ioProcID)
        let aggID = session.aggregateDeviceID
        let ioProc = session.ioProcID
        let tapID = session.tapID
        Self.teardownQueue.addOperation {
            AudioDeviceDestroyIOProcID(aggID, ioProc)
            AudioHardwareDestroyAggregateDevice(aggID)
            AudioHardwareDestroyProcessTap(tapID)
        }
    }

    private enum TapError: LocalizedError {
        case status(String, OSStatus)
        case message(String)

        var errorDescription: String? {
            switch self {
            case .status(let step, let code):
                return "\(step) (OSStatus \(code))"
            case .message(let msg):
                return msg
            }
        }
    }

    private func createSession(
        bundleID: String,
        appPID: pid_t,
        processObjectIDs: [AudioObjectID],
        outputDeviceID: AudioDeviceID,
        initialGain: Float
    ) -> Result<TapSession, TapError> {
        guard let outputUID = Self.deviceUID(for: outputDeviceID) else {
            return .failure(.message("No output device UID"))
        }

        let tapDesc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        tapDesc.isPrivate = true
        tapDesc.muteBehavior = .mutedWhenTapped

        var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &tapID)
        guard tapStatus == noErr, tapID != AudioObjectID(kAudioObjectUnknown) else {
            return .failure(.status("AudioHardwareCreateProcessTap", tapStatus))
        }

        var asbd = AudioStreamBasicDescription()
        var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fmtAddr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let fmtStatus = AudioObjectGetPropertyData(tapID, &fmtAddr, 0, nil, &asbdSize, &asbd)
        guard fmtStatus == noErr,
              asbd.mFormatID == kAudioFormatLinearPCM,
              (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0,
              asbd.mBitsPerChannel == 32,
              asbd.mChannelsPerFrame > 0 else {
            Self.teardownQueue.addOperation {
                AudioHardwareDestroyProcessTap(tapID)
            }
            return .failure(.status("kAudioTapPropertyFormat", fmtStatus))
        }
        let tapChannels = Int(asbd.mChannelsPerFrame)

        let tapUID = Self.tapUID(for: tapID) ?? tapDesc.uuid.uuidString
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchForge Mixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ],
            kAudioAggregateDeviceTapAutoStartKey: true
        ]

        var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggregateDeviceID)
        guard aggStatus == noErr, aggregateDeviceID != AudioObjectID(kAudioObjectUnknown) else {
            Self.teardownQueue.addOperation {
                AudioHardwareDestroyProcessTap(tapID)
            }
            return .failure(.status("AudioHardwareCreateAggregateDevice", aggStatus))
        }

        let gainLock = OSAllocatedUnfairLock<Float>(initialState: initialGain)
        let appliedGainLock = OSAllocatedUnfairLock<Float>(initialState: initialGain)
        let signalStatsLock = OSAllocatedUnfairLock<SignalStats>(initialState: SignalStats())
        let everCapturedLock = self.everCapturedAudioLock
        var ioProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &ioProcID,
            aggregateDeviceID,
            nil
        ) { _, inInputData, _, outOutputData, _ in
            let targetGain = gainLock.withLock { $0 }
            let startGain = appliedGainLock.withLock { current in
                let prev = current
                current = targetGain
                return prev
            }
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

            var channelCounts = [Int](repeating: 0, count: inBuffers.count)
            for idx in 0..<inBuffers.count {
                channelCounts[idx] = Int(inBuffers[idx].mNumberChannels)
            }

            guard let tapIdx = AudioGainMath.tapBufferIndex(
                bufferChannelCounts: channelCounts,
                tapChannels: tapChannels
            ),
                  let inData = inBuffers[tapIdx].mData else {
                for b in outBuffers {
                    if let outData = b.mData {
                        memset(outData, 0, Int(b.mDataByteSize))
                    }
                }
                signalStatsLock.withLock { stats in
                    stats.callbacks += 1
                    stats.lastInPeak = 0
                    stats.lastOutPeak = 0
                }
                return
            }

            let inBuf = inBuffers[tapIdx]
            let inBytes = Int(inBuf.mDataByteSize)
            let inChannels = max(1, Int(inBuf.mNumberChannels))
            let inFloatCount = inBytes / MemoryLayout<Float>.size
            let inPtr = inData.assumingMemoryBound(to: Float.self)

            var computedInPeak: Float = 0.0
            for j in 0..<inFloatCount {
                let mag = abs(inPtr[j])
                if mag > computedInPeak { computedInPeak = mag }
            }
            let inPeak = computedInPeak
            if inPeak >= 1e-6 {
                everCapturedLock.withLock { $0 = true }
            }

            if targetGain <= 0.0 && startGain <= 0.0 {
                for b in outBuffers {
                    if let outData = b.mData {
                        memset(outData, 0, Int(b.mDataByteSize))
                    }
                }
                signalStatsLock.withLock { stats in
                    stats.callbacks += 1
                    if inPeak > stats.maxPeak { stats.maxPeak = inPeak }
                    stats.lastInPeak = inPeak
                    stats.lastOutPeak = 0
                }
                return
            }

            var computedOutPeak: Float = 0.0

            if outBuffers.count == 1 {
                guard let outData = outBuffers[0].mData else { return }
                let outBytes = Int(outBuffers[0].mDataByteSize)
                let outChannels = max(1, Int(outBuffers[0].mNumberChannels))
                let outPtr = outData.assumingMemoryBound(to: Float.self)

                if outChannels == 1 && inChannels > 1 {
                    let inFrames = inFloatCount / inChannels
                    let outFrames = outBytes / MemoryLayout<Float>.size
                    let frames = min(inFrames, outFrames)
                    let norm = Float(1.0) / Float(inChannels)
                    let gainStep = frames > 1 ? (targetGain - startGain) / Float(frames) : 0
                    for frame in 0..<frames {
                        var sum: Float = 0.0
                        let base = frame * inChannels
                        for ch in 0..<inChannels {
                            sum += inPtr[base + ch]
                        }
                        let g = frames > 1 ? (startGain + gainStep * Float(frame)) : targetGain
                        let s = AudioGainMath.applyGain(sum * norm, gain: g)
                        outPtr[frame] = s
                        let mag = abs(s)
                        if mag > computedOutPeak { computedOutPeak = mag }
                    }
                    let writtenBytes = frames * MemoryLayout<Float>.size
                    if writtenBytes < outBytes {
                        memset(outData.advanced(by: writtenBytes), 0, outBytes - writtenBytes)
                    }
                } else {
                    let sampleCount = min(inBytes, outBytes) / MemoryLayout<Float>.size
                    let frames = max(1, sampleCount / inChannels)
                    let gainStep = frames > 1 ? (targetGain - startGain) / Float(frames) : 0
                    for j in 0..<sampleCount {
                        let frame = j / inChannels
                        let g = frames > 1 ? (startGain + gainStep * Float(frame)) : targetGain
                        let s = AudioGainMath.applyGain(inPtr[j], gain: g)
                        outPtr[j] = s
                        let mag = abs(s)
                        if mag > computedOutPeak { computedOutPeak = mag }
                    }
                    let writtenBytes = sampleCount * MemoryLayout<Float>.size
                    if writtenBytes < outBytes {
                        memset(outData.advanced(by: writtenBytes), 0, outBytes - writtenBytes)
                    }
                }
            } else {
                let inFrameCount = inFloatCount / inChannels
                for ch in 0..<outBuffers.count {
                    guard let outData = outBuffers[ch].mData else { continue }
                    let outBytes = Int(outBuffers[ch].mDataByteSize)
                    let outSamples = outBytes / MemoryLayout<Float>.size
                    let framesToWrite = min(inFrameCount, outSamples)
                    let outPtr = outData.assumingMemoryBound(to: Float.self)
                    let srcChannel = inChannels == 1 ? 0 : (ch % inChannels)
                    let gainStep = framesToWrite > 1 ? (targetGain - startGain) / Float(framesToWrite) : 0
                    for frame in 0..<framesToWrite {
                        let g = framesToWrite > 1 ? (startGain + gainStep * Float(frame)) : targetGain
                        let s = AudioGainMath.applyGain(inPtr[frame * inChannels + srcChannel], gain: g)
                        outPtr[frame] = s
                        let mag = abs(s)
                        if mag > computedOutPeak { computedOutPeak = mag }
                    }
                    let writtenBytes = framesToWrite * MemoryLayout<Float>.size
                    if writtenBytes < outBytes {
                        memset(outData.advanced(by: writtenBytes), 0, outBytes - writtenBytes)
                    }
                }
            }

            let outPeak = computedOutPeak
            signalStatsLock.withLock { stats in
                stats.callbacks += 1
                if inPeak > stats.maxPeak {
                    stats.maxPeak = inPeak
                }
                stats.lastInPeak = inPeak
                stats.lastOutPeak = outPeak
            }
        }

        guard ioStatus == noErr, let createdIOProc = ioProcID else {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            return .failure(.status("AudioDeviceCreateIOProcIDWithBlock", ioStatus))
        }

        let startStatus = AudioDeviceStart(aggregateDeviceID, createdIOProc)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggregateDeviceID, createdIOProc)
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            AudioHardwareDestroyProcessTap(tapID)
            return .failure(.status("AudioDeviceStart", startStatus))
        }

        return .success(
            TapSession(
                bundleID: bundleID,
                appPID: appPID,
                processObjectIDs: processObjectIDs,
                tapID: tapID,
                aggregateDeviceID: aggregateDeviceID,
                ioProcID: createdIOProc,
                outputDeviceID: outputDeviceID,
                gainLock: gainLock,
                signalStatsLock: signalStatsLock
            )
        )
    }

    private func matchingProcessObjectIDs(bundleID: String, appPID: pid_t) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var matched = Set<AudioObjectID>()

        if AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
           size > 0 {
            let count = Int(size) / MemoryLayout<AudioObjectID>.size
            var list = [AudioObjectID](repeating: 0, count: count)
            if AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &list) == noErr {
                var pidAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyPID,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                var bidAddr = AudioObjectPropertyAddress(
                    mSelector: kAudioProcessPropertyBundleID,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                let ownPID = ProcessInfo.processInfo.processIdentifier
                for obj in list {
                    var pid: pid_t = 0
                    var pidSize = UInt32(MemoryLayout<pid_t>.size)
                    _ = AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pidSize, &pid)
                    if pid == ownPID && appPID != ownPID {
                        continue
                    }

                    var bid: CFString = "" as CFString
                    var bidSize = UInt32(MemoryLayout<CFString>.size)
                    var bundleStr = ""
                    if withUnsafeMutablePointer(to: &bid, { ptr in
                        AudioObjectGetPropertyData(obj, &bidAddr, 0, nil, &bidSize, ptr)
                    }) == noErr {
                        bundleStr = bid as String
                    }

                    let ownerPID = ResponsibleProcessResolver.regularAppOwnerPID(of: pid)
                    if (appPID > 0 && ownerPID == appPID) || AudioGainMath.processMatchesApp(
                        processBundleID: bundleStr,
                        processPID: pid,
                        appBundleID: bundleID,
                        appPID: appPID
                    ) {
                        matched.insert(obj)
                    }
                }
            }
        }

        if matched.isEmpty && appPID > 0 {
            var pid = appPID
            var objID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
            var translateAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var objSize = UInt32(MemoryLayout<AudioObjectID>.size)
            let status = AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &translateAddr,
                UInt32(MemoryLayout<pid_t>.size),
                &pid,
                &objSize,
                &objID
            )
            if status == noErr && objID != AudioObjectID(kAudioObjectUnknown) {
                matched.insert(objID)
            }
        }

        return matched.sorted()
    }

    private static func tapUID(for tapID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr else { return nil }
        let str = uid as String
        return str.isEmpty ? nil : str
    }

    private static func deviceUID(for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        return status == noErr ? (uid as String) : nil
    }
}
