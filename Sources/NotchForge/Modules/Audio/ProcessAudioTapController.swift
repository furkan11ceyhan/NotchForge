import Foundation
import CoreAudio
import AudioToolbox
import os
import NotchForgeCore

@available(macOS 14.2, *)
public final class ProcessAudioTapController {
    public static let shared = ProcessAudioTapController()

    private final class TapSession {
        let bundleID: String
        let appPID: pid_t
        let processObjectIDs: [AudioObjectID]
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let outputDeviceID: AudioDeviceID
        let gainLock: OSAllocatedUnfairLock<Float>

        init(
            bundleID: String,
            appPID: pid_t,
            processObjectIDs: [AudioObjectID],
            tapID: AudioObjectID,
            aggregateDeviceID: AudioObjectID,
            ioProcID: AudioDeviceIOProcID,
            outputDeviceID: AudioDeviceID,
            initialGain: Float
        ) {
            self.bundleID = bundleID
            self.appPID = appPID
            self.processObjectIDs = processObjectIDs
            self.tapID = tapID
            self.aggregateDeviceID = aggregateDeviceID
            self.ioProcID = ioProcID
            self.outputDeviceID = outputDeviceID
            self.gainLock = OSAllocatedUnfairLock(initialState: initialGain)
        }
    }

    private let lock = NSLock()
    private var sessions: [String: TapSession] = [:]

    private init() {}

    public func activeBundleIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(sessions.keys)
    }

    @discardableResult
    public func setVolume(
        bundleID: String,
        appPID: pid_t,
        volume: Double,
        isMuted: Bool,
        outputDeviceID: AudioDeviceID
    ) -> (active: Bool, error: String?) {
        if !AudioGainMath.needsProcessTap(volume: volume, isMuted: isMuted) {
            destroyTap(bundleID: bundleID)
            return (false, nil)
        }

        guard outputDeviceID != 0 else {
            return (false, "No default output device")
        }

        let gain = AudioGainMath.effectiveGain(volume: volume, isMuted: isMuted)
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

    private func teardown(session: TapSession) {
        AudioDeviceStop(session.aggregateDeviceID, session.ioProcID)
        AudioDeviceDestroyIOProcID(session.aggregateDeviceID, session.ioProcID)
        AudioHardwareDestroyAggregateDevice(session.aggregateDeviceID)
        AudioHardwareDestroyProcessTap(session.tapID)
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
        tapDesc.name = "NotchForge-\(bundleID)"
        tapDesc.isPrivate = true
        tapDesc.isMixdown = true
        tapDesc.muteBehavior = .mutedWhenTapped

        var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &tapID)
        guard tapStatus == noErr else {
            return .failure(.status("AudioHardwareCreateProcessTap", tapStatus))
        }

        let tapUID = tapDesc.uuid.uuidString
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchForge Mixer (\(bundleID))",
            kAudioAggregateDeviceUIDKey: "com.notchforge.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [
                [
                    kAudioSubDeviceUIDKey: outputUID,
                    kAudioSubDeviceDriftCompensationKey: false
                ]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &aggregateDeviceID)
        guard aggStatus == noErr else {
            AudioHardwareDestroyProcessTap(tapID)
            return .failure(.status("AudioHardwareCreateAggregateDevice", aggStatus))
        }

        let gainLock = OSAllocatedUnfairLock<Float>(initialState: initialGain)
        var ioProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &ioProcID,
            aggregateDeviceID,
            nil
        ) { _, inInputData, _, outOutputData, _ in
            let g = gainLock.withLock { $0 }
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)
            for i in 0..<outBuffers.count {
                guard let outData = outBuffers[i].mData else { continue }
                let outBytes = Int(outBuffers[i].mDataByteSize)
                if i < inBuffers.count, let inData = inBuffers[i].mData {
                    let inBytes = Int(inBuffers[i].mDataByteSize)
                    let sampleCount = min(inBytes, outBytes) / MemoryLayout<Float>.size
                    let inPtr = inData.assumingMemoryBound(to: Float.self)
                    let outPtr = outData.assumingMemoryBound(to: Float.self)
                    if g <= 0.0 {
                        memset(outData, 0, outBytes)
                    } else {
                        for j in 0..<sampleCount {
                            outPtr[j] = AudioGainMath.applyGain(inPtr[j], gain: g)
                        }
                        let writtenBytes = sampleCount * MemoryLayout<Float>.size
                        if writtenBytes < outBytes {
                            memset(outData.advanced(by: writtenBytes), 0, outBytes - writtenBytes)
                        }
                    }
                } else {
                    memset(outData, 0, outBytes)
                }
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
                initialGain: initialGain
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
                for obj in list {
                    var pid: pid_t = 0
                    var pidSize = UInt32(MemoryLayout<pid_t>.size)
                    _ = AudioObjectGetPropertyData(obj, &pidAddr, 0, nil, &pidSize, &pid)

                    var bid: CFString = "" as CFString
                    var bidSize = UInt32(MemoryLayout<CFString>.size)
                    var bundleStr = ""
                    if withUnsafeMutablePointer(to: &bid, { ptr in
                        AudioObjectGetPropertyData(obj, &bidAddr, 0, nil, &bidSize, ptr)
                    }) == noErr {
                        bundleStr = bid as String
                    }

                    if AudioGainMath.processMatchesApp(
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
