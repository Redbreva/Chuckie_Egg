import AVFoundation
import ChuckieEggCore
import Foundation

/// SN76489-style synthesized BBC Micro Chuckie Egg audio using AVAudioEngine.
/// Plays motion clicks/sweeps, egg/grain pickups, bonus countdown ticks, extra-life chime,
/// and the exact 16-note `dead_tune` from ChuckieEgg_BBC_Disassembly.
final class AudioEngine {
    var soundEnabled: Bool = true

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private let sampleRate: Double = 44100.0
    private let lock = NSLock()

    private struct Tone {
        var freq: Double
        var endFreq: Double
        var phase: Double = 0
        var elapsed: Double = 0
        var duration: Double
        var amp: Double
        var delay: Double = 0
        var square: Bool = true
    }

    private var tones: [Tone] = []

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let src = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self = self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let out = abl[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let sr = self.sampleRate

            self.lock.lock()
            let enabled = self.soundEnabled
            for i in 0..<Int(frameCount) {
                var sum = 0.0
                if enabled {
                    var idx = self.tones.count - 1
                    while idx >= 0 {
                        if self.tones[idx].delay > 0 {
                            self.tones[idx].delay -= 1.0 / sr
                            idx -= 1
                            continue
                        }
                        let t = self.tones[idx].elapsed / max(0.001, self.tones[idx].duration)
                        if t >= 1.0 {
                            self.tones.remove(at: idx)
                            idx -= 1
                            continue
                        }
                        let f = self.tones[idx].freq + (self.tones[idx].endFreq - self.tones[idx].freq) * t
                        self.tones[idx].phase += f / sr
                        let env = (1.0 - t) * self.tones[idx].amp
                        let wave = self.tones[idx].square
                            ? ((self.tones[idx].phase.truncatingRemainder(dividingBy: 1.0) < 0.5) ? 1.0 : -1.0)
                            : sin(self.tones[idx].phase * 2.0 * .pi)
                        sum += wave * env
                        self.tones[idx].elapsed += 1.0 / sr
                        idx -= 1
                    }
                }
                out[i] = Float(max(-0.45, min(0.45, sum)))
            }
            self.lock.unlock()
            return noErr
        }
        self.node = src
        engine.attach(src)
        engine.connect(src, to: engine.mainMixerNode, format: format)
        try? engine.start()
    }

    private func bbcPitchToHz(_ pitch: Int) -> Double {
        // BBC Micro SOUND pitch maps 0..255 (~130 Hz C3 + quarter-tones)
        let clamped = max(1, min(255, pitch))
        return 110.0 * pow(2.0, Double(clamped - 40) / 48.0)
    }

    func play(events: [AudioEvent]) {
        guard soundEnabled, !events.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        for ev in events {
            switch ev {
            case .step:
                tones.append(Tone(freq: 290, endFreq: 180, duration: 0.032, amp: 0.14))
            case .ladder:
                tones.append(Tone(freq: 520, endFreq: 680, duration: 0.036, amp: 0.14))
            case .jump(let p):
                let hz = bbcPitchToHz(p)
                tones.append(Tone(freq: hz, endFreq: hz * 1.12, duration: 0.04, amp: 0.13))
            case .fall(let p):
                let hz = bbcPitchToHz(p)
                tones.append(Tone(freq: hz, endFreq: hz * 0.85, duration: 0.04, amp: 0.13))
            case .egg:
                tones.append(Tone(freq: 780, endFreq: 1520, duration: 0.11, amp: 0.22))
            case .grain:
                tones.append(Tone(freq: 620, endFreq: 980, duration: 0.09, amp: 0.20))
            case .bonusTick:
                tones.append(Tone(freq: 1040, endFreq: 1040, duration: 0.035, amp: 0.16))
            case .extraLife:
                tones.append(Tone(freq: 659, endFreq: 659, duration: 0.08, amp: 0.22, delay: 0.00))
                tones.append(Tone(freq: 880, endFreq: 880, duration: 0.08, amp: 0.22, delay: 0.08))
                tones.append(Tone(freq: 1318, endFreq: 1318, duration: 0.16, amp: 0.24, delay: 0.16))
            case .deadTune:
                tones.removeAll(keepingCapacity: true)
                var offset = 0.0
                for n in ChuckieData.deadTuneNotes {
                    let dur = max(0.04, Double(n.duration) * 0.045)
                    let hz = bbcPitchToHz(n.pitch + 60)
                    tones.append(Tone(freq: hz, endFreq: hz * 0.96, duration: dur, amp: 0.22, delay: offset))
                    offset += dur + 0.01
                }
            }
        }
    }
}
