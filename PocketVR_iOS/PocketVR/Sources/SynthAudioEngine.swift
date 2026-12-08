import Foundation
import AVFoundation
import AudioToolbox

/// Procedural low-latency sound effects + Beat Saber synth beat generator mirroring Android `SynthAudio.kt`.
final class SynthAudioEngine {
    static let shared = SynthAudioEngine()

    private let engine = AVAudioEngine()
    private let fxPlayer = AVAudioPlayerNode()
    private let musicPlayer = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var musicTimer: Timer?
    private var stepIdx: Int = 0
    private var started = false

    private init() {
        setup()
    }

    private func setup() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            engine.attach(fxPlayer)
            engine.attach(musicPlayer)
            engine.connect(fxPlayer, to: engine.mainMixerNode, format: format)
            engine.connect(musicPlayer, to: engine.mainMixerNode, format: format)
            try engine.start()
            fxPlayer.play()
            musicPlayer.play()
            started = true
        } catch {
            started = false
        }
    }

    private func ensureRunning() {
        if !started || !engine.isRunning {
            setup()
        }
    }

    func playUiClick() {
        playTone(freqStart: 680, freqEnd: 920, duration: 0.045, gain: 0.14)
    }

    func playSaberCut(combo: Int = 1) {
        let base = Float(280 + min(combo, 12) * 28)
        playTone(freqStart: base * 1.4, freqEnd: base * 0.45, duration: 0.11, gain: 0.25)
    }

    func playLaserShot() {
        playTone(freqStart: 1200, freqEnd: 260, duration: 0.10, gain: 0.20)
    }

    func playBasketScore() {
        playTone(freqStart: 523, freqEnd: 784, duration: 0.16, gain: 0.22)
    }

    func playAirHockeyHit() {
        playTone(freqStart: 420, freqEnd: 190, duration: 0.06, gain: 0.24)
    }

    func playLevelComplete() {
        playTone(freqStart: 440, freqEnd: 880, duration: 0.22, gain: 0.22)
    }

    func vibrateLight() {
        AudioServicesPlaySystemSound(1519)
    }

    func startBeatSaberMusic(bpm: Double = 122) {
        stopBeatSaberMusic()
        stepIdx = 0
        let interval = 60.0 / max(80.0, bpm) / 2.0
        musicTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let s = self.stepIdx
            self.stepIdx &+= 1
            if s % 4 == 0 {
                self.playTone(freqStart: 115, freqEnd: 48, duration: 0.14, gain: 0.22, onMusicBus: true)
            } else if s % 4 == 2 {
                self.playTone(freqStart: 220, freqEnd: 130, duration: 0.09, gain: 0.12, onMusicBus: true)
            }
            let bassNotes: [Float] = [110, 110, 146.8, 130.8, 98, 98, 164.8, 130.8]
            let f = bassNotes[s % bassNotes.count]
            self.playTone(freqStart: f, freqEnd: f * 0.98, duration: 0.12, gain: 0.08, onMusicBus: true)
        }
    }

    func stopBeatSaberMusic() {
        musicTimer?.invalidate()
        musicTimer = nil
    }

    private func playTone(freqStart: Float, freqEnd: Float, duration: Double, gain: Float, onMusicBus: Bool = false) {
        ensureRunning()
        guard started else { return }
        let sr = Float(format.sampleRate)
        let frameCount = AVAudioFrameCount(max(64, Int(duration * Double(sr))))
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let ptr = buf.floatChannelData?[0] else { return }
        buf.frameLength = frameCount
        var phase: Float = 0
        for i in 0..<Int(frameCount) {
            let t = Float(i) / Float(frameCount)
            let f = freqStart + (freqEnd - freqStart) * t
            let env = (1.0 - t) * min(1.0, t * 25.0)
            phase += 2.0 * .pi * f / sr
            ptr[i] = sin(phase) * env * gain
        }
        let target = onMusicBus ? musicPlayer : fxPlayer
        target.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
    }
}
