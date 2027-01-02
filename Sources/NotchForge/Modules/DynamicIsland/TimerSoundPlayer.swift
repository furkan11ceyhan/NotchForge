import Foundation
import AVFoundation
import AppKit
import Combine
import NotchForgeCore

public final class TimerSoundPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    public static let shared = TimerSoundPlayer()

    @Published public private(set) var isPlaying: Bool = false

    private var activePlayer: AVAudioPlayer?
    private var cachedWAV: [TimerSoundPreset: Data] = [:]
    private var remainingRepeats: Int = 0
    private var repeatWorkItem: DispatchWorkItem?
    private var currentPreset: TimerSoundPreset = .pomodoroBell
    private var currentVolume: Double = 0.85

    private override init() {
        super.init()
    }

    public func play(preset: TimerSoundPreset, volume: Double, repeatCount: Int = 1) {
        let perform = { [weak self] in
            guard let self = self else { return }
            self.stop()

            let vol = TimerSoundSynthesizer.clampVolume(volume)
            let repeats = TimerSoundSynthesizer.clampRepeatCount(repeatCount)
            guard vol > 0.001 else { return }

            self.currentPreset = preset
            self.currentVolume = vol

            do {
                let player: AVAudioPlayer
                if let sysName = preset.systemSoundFileName {
                    let url = URL(fileURLWithPath: "/System/Library/Sounds/\(sysName).aiff")
                    player = try AVAudioPlayer(contentsOf: url)
                } else {
                    let wavData: Data
                    if let cached = self.cachedWAV[preset] {
                        wavData = cached
                    } else if let generated = TimerSoundSynthesizer.synthesizeWAV(preset: preset) {
                        self.cachedWAV[preset] = generated
                        wavData = generated
                    } else {
                        self.playFallback(preset: preset)
                        return
                    }
                    player = try AVAudioPlayer(data: wavData)
                }

                player.volume = Float(vol)
                player.delegate = self
                player.prepareToPlay()

                if player.play() {
                    self.activePlayer = player
                    self.remainingRepeats = repeats - 1
                    self.isPlaying = true
                } else {
                    self.playFallback(preset: preset)
                }
            } catch {
                self.playFallback(preset: preset)
            }
        }

        if Thread.isMainThread {
            perform()
        } else {
            DispatchQueue.main.async(execute: perform)
        }
    }

    public func playPreview(preset: TimerSoundPreset, volume: Double) {
        play(preset: preset, volume: volume, repeatCount: 1)
    }

    public func stop() {
        let perform = { [weak self] in
            guard let self = self else { return }
            self.repeatWorkItem?.cancel()
            self.repeatWorkItem = nil
            self.remainingRepeats = 0
            if let player = self.activePlayer {
                player.delegate = nil
                player.stop()
                self.activePlayer = nil
            }
            if self.isPlaying {
                self.isPlaying = false
            }
        }

        if Thread.isMainThread {
            perform()
        } else {
            DispatchQueue.main.async(execute: perform)
        }
    }

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.activePlayer === player else { return }
            if self.remainingRepeats > 0 {
                self.remainingRepeats -= 1
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self, let active = self.activePlayer else { return }
                    active.volume = Float(self.currentVolume)
                    active.currentTime = 0
                    if !active.play() {
                        self.activePlayer = nil
                        self.remainingRepeats = 0
                        self.isPlaying = false
                    }
                }
                self.repeatWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            } else {
                self.activePlayer = nil
                self.isPlaying = false
            }
        }
    }

    private func playFallback(preset: TimerSoundPreset) {
        let name = preset.systemSoundFileName ?? "Glass"
        NSSound(named: NSSound.Name(name))?.play()
    }
}
