import AVFoundation
import ChuckieEggCore
import Foundation

/// Dual-mode stereo audio engine (44.1 kHz):
///   - In HI-RES mode (F12 on): ZERO square waves! Warm acoustic/orchestral synthesis
///     (marimba, wooden taps, celesta chimes, harp arpeggios, mellow flute/ocarina,
///     plucked upright bass, soft wood-drum, stereo cross-fed hall reverb).
///   - In BBC MICRO mode (F12 off): authentic 1983 TI SN76489 chip SFX.
///   - Music (`F4` toggle): joyful storybook barn-dance soundtrack (or playful chase when duck loose).
final class AudioEngine {
    var soundEnabled: Bool = true
    var musicEnabled: Bool = true
    var hiResAudio: Bool = true

    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private let sampleRate: Double = 44_100.0
    private let lock = NSLock()

    private enum WaveKind {
        case sine
        case warmPluck     // filtered sine + gentle 2nd/3rd harmonic decay
        case marimba       // fundamental + woody 4x overtone transient
        case celesta       // bell-like pure sine + bright 2x/3x shimmer
        case square        // BBC Micro retro mode only
    }

    private struct Voice {
        var freq: Double
        var endFreq: Double
        var phase: Double = 0
        var elapsed: Double = 0
        var duration: Double
        var amp: Double
        var delay: Double = 0
        var pan: Double = 0.5   // 0=left, 1=right
        var wave: WaveKind
        var attack: Double = 0.004
        var reverbSend: Double = 0.25
    }

    private var voices: [Voice] = []
    private var stepToggle = false
    private var ladderToggle = false

    // Music sequencer state (runs on audio thread)
    private var isTitle = true
    private var isPaused = false
    private var duckLoose = false
    private var lowTime = false
    private var clockFrozen = false

    private var musicTime = 0.0
    private var lastStep = -1
    private var bassPhase = 0.0
    private var bassFreq = 98.0
    private var bassEnv = 0.0

    private var arpPhase = 0.0
    private var arpFreq = 392.0
    private var arpEnv = 0.0
    private var arpPan = 0.5

    private var leadPhase = 0.0
    private var leadFreq = 587.33
    private var leadTargetFreq = 587.33
    private var leadEnv = 0.0
    private var vibPhase = 0.0

    private var drumPhase = 0.0
    private var drumEnv = 0.0
    private var shakeEnv = 0.0
    private var noiseState: UInt32 = 0x5A3C_9E17
    private var noiseFilt = 0.0

    // Warm stereo cross-fed reverb delay lines (low-pass damped)
    private var delayL = [Float](repeating: 0, count: 9_261)  // ~210 ms
    private var delayR = [Float](repeating: 0, count: 13_009) // ~295 ms
    private var dIdxL = 0
    private var dIdxR = 0
    private var lpL = 0.0
    private var lpR = 0.0

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let src = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let outL = abl[0].mData!.assumingMemoryBound(to: Float.self)
            let outR = abl[1].mData!.assumingMemoryBound(to: Float.self)
            self.render(left: outL, right: outR, count: Int(frameCount))
            return noErr
        }
        self.node = src
        engine.attach(src)
        engine.connect(src, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.52
        try? engine.start()
    }

    func updateContext(phase: GamePhase, duckLoose: Bool, lowTime: Bool, clockFrozen: Bool, hiRes: Bool) {
        lock.lock()
        self.isTitle = (phase == .title)
        self.isPaused = (phase == .paused)
        self.duckLoose = duckLoose
        self.lowTime = lowTime
        self.clockFrozen = clockFrozen
        self.hiResAudio = hiRes
        lock.unlock()
    }

    private func bbcPitchToHz(_ pitch: Int) -> Double {
        let clamped = max(1, min(255, pitch))
        return 110.0 * pow(2.0, Double(clamped - 40) / 48.0)
    }

    private func midiToHz(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    func play(events: [AudioEvent]) {
        lock.lock()
        let enabled = soundEnabled
        let hiRes = hiResAudio
        defer { lock.unlock() }
        guard enabled, !events.isEmpty else { return }

        for ev in events {
            if hiRes {
                appendHiRes(ev)
            } else {
                appendBBC(ev)
            }
        }
    }

    // ---------------- 2027 Acoustic / Orchestral SFX (ZERO square waves!) ----------------

    private func appendHiRes(_ ev: AudioEvent) {
        switch ev {
        case .step:
            stepToggle.toggle()
            let f = stepToggle ? 175.0 : 158.0
            voices.append(Voice(freq: f, endFreq: 86.0, duration: 0.032, amp: 0.10, pan: stepToggle ? 0.44 : 0.56, wave: .sine, attack: 0.002, reverbSend: 0.08))
        case .ladder:
            ladderToggle.toggle()
            let f = ladderToggle ? 430.0 : 495.0
            voices.append(Voice(freq: f, endFreq: f * 0.96, duration: 0.048, amp: 0.12, pan: ladderToggle ? 0.42 : 0.58, wave: .marimba, attack: 0.002, reverbSend: 0.16))
        case .jump(let p):
            let hz = bbcPitchToHz(p) * 1.15
            voices.append(Voice(freq: hz, endFreq: hz * 1.14, duration: 0.055, amp: 0.09, pan: 0.5, wave: .warmPluck, attack: 0.006, reverbSend: 0.18))
        case .fall(let p):
            let hz = bbcPitchToHz(p)
            voices.append(Voice(freq: hz, endFreq: max(120, hz * 0.86), duration: 0.055, amp: 0.08, pan: 0.5, wave: .sine, attack: 0.006, reverbSend: 0.16))
        case .egg:
            // Sparkling ascending celesta triad (G5 - B5 - D6 - G6)
            let notes = [79, 83, 86, 91]
            for (i, m) in notes.enumerated() {
                let hz = midiToHz(m)
                voices.append(Voice(freq: hz, endFreq: hz, duration: 0.28 + Double(i) * 0.05, amp: 0.15, delay: Double(i) * 0.032, pan: 0.35 + Double(i) * 0.10, wave: .celesta, attack: 0.003, reverbSend: 0.42))
            }
        case .grain:
            // Warm rustic chime + cool crystalline shimmer chord (clock freeze)
            let notes = [67, 74, 81, 86]
            for (i, m) in notes.enumerated() {
                let hz = midiToHz(m)
                voices.append(Voice(freq: hz, endFreq: hz, duration: 0.36, amp: 0.13, delay: Double(i) * 0.024, pan: 0.28 + Double(i) * 0.14, wave: .celesta, attack: 0.004, reverbSend: 0.48))
            }
        case .bonusTick:
            voices.append(Voice(freq: 1174.66, endFreq: 1174.66, duration: 0.055, amp: 0.09, pan: 0.5, wave: .marimba, attack: 0.001, reverbSend: 0.22))
        case .extraLife:
            // Joyful harp-and-celesta fanfare arpeggio (E5 - G#5 - B5 - E6)
            let chord = [76, 80, 83, 88, 92]
            for (i, m) in chord.enumerated() {
                let hz = midiToHz(m)
                voices.append(Voice(freq: hz, endFreq: hz, duration: 0.48, amp: 0.16, delay: Double(i) * 0.055, pan: 0.25 + Double(i) * 0.125, wave: .celesta, attack: 0.003, reverbSend: 0.52))
            }
        case .deadTune:
            // Exact 16-note 1983 melody rearranged for warm plucked pizzicato strings + marimba!
            voices.removeAll(keepingCapacity: true)
            var offset = 0.0
            for (i, n) in ChuckieData.deadTuneNotes.enumerated() {
                let dur = max(0.08, Double(n.duration) * 0.052)
                let hz = bbcPitchToHz(n.pitch + 60)
                let pan = 0.35 + 0.30 * sin(Double(i) * 0.7)
                voices.append(Voice(freq: hz, endFreq: hz * 0.992, duration: dur * 1.4, amp: 0.18, delay: offset, pan: pan, wave: .warmPluck, attack: 0.004, reverbSend: 0.42))
                voices.append(Voice(freq: hz * 0.5, endFreq: hz * 0.496, duration: dur * 1.3, amp: 0.11, delay: offset, pan: 1.0 - pan, wave: .marimba, attack: 0.003, reverbSend: 0.30))
                offset += dur + 0.012
            }
        }
    }

    // ---------------- Authentic 1983 BBC Micro SN76489 Chip SFX ----------------

    private func appendBBC(_ ev: AudioEvent) {
        switch ev {
        case .step:
            voices.append(Voice(freq: 290, endFreq: 180, duration: 0.032, amp: 0.13, wave: .square, reverbSend: 0))
        case .ladder:
            voices.append(Voice(freq: 520, endFreq: 680, duration: 0.036, amp: 0.13, wave: .square, reverbSend: 0))
        case .jump(let p):
            let hz = bbcPitchToHz(p)
            voices.append(Voice(freq: hz, endFreq: hz * 1.12, duration: 0.04, amp: 0.12, wave: .square, reverbSend: 0))
        case .fall(let p):
            let hz = bbcPitchToHz(p)
            voices.append(Voice(freq: hz, endFreq: hz * 0.85, duration: 0.04, amp: 0.12, wave: .square, reverbSend: 0))
        case .egg:
            voices.append(Voice(freq: 780, endFreq: 1520, duration: 0.11, amp: 0.19, wave: .square, reverbSend: 0))
        case .grain:
            voices.append(Voice(freq: 620, endFreq: 980, duration: 0.09, amp: 0.17, wave: .square, reverbSend: 0))
        case .bonusTick:
            voices.append(Voice(freq: 1040, endFreq: 1040, duration: 0.035, amp: 0.14, wave: .square, reverbSend: 0))
        case .extraLife:
            voices.append(Voice(freq: 659, endFreq: 659, duration: 0.08, amp: 0.19, delay: 0.00, wave: .square, reverbSend: 0))
            voices.append(Voice(freq: 880, endFreq: 880, duration: 0.08, amp: 0.19, delay: 0.08, wave: .square, reverbSend: 0))
            voices.append(Voice(freq: 1318, endFreq: 1318, duration: 0.16, amp: 0.21, delay: 0.16, wave: .square, reverbSend: 0))
        case .deadTune:
            voices.removeAll(keepingCapacity: true)
            var offset = 0.0
            for n in ChuckieData.deadTuneNotes {
                let dur = max(0.04, Double(n.duration) * 0.045)
                let hz = bbcPitchToHz(n.pitch + 60)
                voices.append(Voice(freq: hz, endFreq: hz * 0.96, duration: dur, amp: 0.19, delay: offset, wave: .square, reverbSend: 0))
                offset += dur + 0.01
            }
        }
    }

    // ---------------- Audio Render Loop ----------------

    private func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        lock.lock()
        let sfxOn = soundEnabled
        let musOn = musicEnabled && !isPaused
        let title = isTitle
        let chase = duckLoose || lowTime
        let frozen = clockFrozen
        lock.unlock()

        let dt = 1.0 / sampleRate
        let twoPi = 2.0 * Double.pi

        // Joyful G-major storybook barn-dance chord progression (or D-minor chase when Duck loose!)
        let calmChords: [[Int]] = [
            [55, 59, 62, 67], // G major
            [52, 55, 59, 64], // E minor
            [48, 52, 55, 60], // C major
            [50, 54, 57, 62], // D major
        ]
        let chaseChords: [[Int]] = [
            [50, 53, 57, 62], // D minor
            [46, 50, 53, 58], // Bb major
            [48, 52, 55, 60], // C major
            [45, 49, 52, 57], // A major
        ]
        let calmMelody: [Int] = [
            79, 76, 74, 71,  74, 76, 79, 83,
            81, 79, 76, 74,  76, 74, 71, 67,
            72, 74, 76, 79,  81, 79, 76, 72,
            74, 78, 81, 79,  76, 74, 71, 74,
        ]
        let chaseMelody: [Int] = [
            74, 77, 81, 80,  77, 74, 72, 74,
            70, 74, 77, 76,  74, 70, 69, 70,
            72, 76, 79, 77,  76, 72, 70, 72,
            73, 76, 81, 79,  76, 73, 70, 69,
        ]

        for i in 0..<count {
            var dryL = 0.0, dryR = 0.0
            var revL = 0.0, revR = 0.0

            // -------- 1. SFX Voices
            if sfxOn {
                lock.lock()
                var idx = voices.count - 1
                while idx >= 0 {
                    if voices[idx].delay > 0 {
                        voices[idx].delay -= dt
                        idx -= 1
                        continue
                    }
                    let d = max(0.001, voices[idx].duration)
                    let t = voices[idx].elapsed / d
                    if t >= 1.0 {
                        voices.remove(at: idx)
                        idx -= 1
                        continue
                    }
                    let f = voices[idx].freq + (voices[idx].endFreq - voices[idx].freq) * t
                    voices[idx].phase += f * dt
                    if voices[idx].phase >= 1.0 { voices[idx].phase -= 1.0 }
                    let p = voices[idx].phase

                    let att = min(1.0, voices[idx].elapsed / max(0.001, voices[idx].attack))
                    let dec: Double
                    let sample: Double
                    switch voices[idx].wave {
                    case .sine:
                        dec = (1.0 - t) * (1.0 - t)
                        sample = sin(p * twoPi)
                    case .warmPluck:
                        dec = exp(-t * 3.8)
                        let hDecay = exp(-t * 7.0)
                        sample = sin(p * twoPi) * 0.72 + sin(p * twoPi * 2.0) * 0.22 * hDecay + sin(p * twoPi * 3.0) * 0.08 * hDecay
                    case .marimba:
                        dec = exp(-t * 5.2)
                        sample = sin(p * twoPi) * 0.80 + sin(p * twoPi * 4.0) * 0.20 * exp(-t * 14.0)
                    case .celesta:
                        dec = exp(-t * 3.2)
                        sample = sin(p * twoPi) * 0.68 + sin(p * twoPi * 2.0) * 0.20 * exp(-t * 5.0) + sin(p * twoPi * 3.0) * 0.12 * exp(-t * 8.0)
                    case .square:
                        dec = 1.0 - t
                        sample = p < 0.5 ? 1.0 : -1.0
                    }

                    let v = sample * voices[idx].amp * att * dec
                    let gR = voices[idx].pan
                    let gL = 1.0 - gR
                    dryL += v * gL * 1.4
                    dryR += v * gR * 1.4
                    revL += v * gL * voices[idx].reverbSend
                    revR += v * gR * voices[idx].reverbSend

                    voices[idx].elapsed += dt
                    idx -= 1
                }
                lock.unlock()
            }

            // -------- 2. Warm Acoustic Storybook Music (`F4`, zero square waves!)
            if musOn {
                let bpm = frozen ? 92.0 : (chase ? 136.0 : (title ? 98.0 : 118.0))
                let stepDur = 60.0 / (bpm * 2.0) // jaunty 8th-note bounce
                musicTime += dt
                let stepIdx = Int(musicTime / stepDur)

                if stepIdx != lastStep {
                    lastStep = stepIdx
                    let bar = (stepIdx / 8) % 4
                    let beat = stepIdx % 8
                    let chord = (chase ? chaseChords : calmChords)[bar]

                    // Upright plucked acoustic bass on downbeats & fifths
                    if beat == 0 || beat == 4 {
                        bassFreq = midiToHz(chord[beat == 0 ? 0 : 2] - 12)
                        bassEnv = title ? 0.42 : 0.68
                    }
                    // Stereo fingerpicked harp/guitar arpeggio every 8th note
                    let arpIdx = [0, 1, 2, 3, 2, 1, 3, 2][beat]
                    arpFreq = midiToHz(chord[arpIdx] + 12)
                    arpEnv = title ? 0.30 : 0.36
                    arpPan = 0.25 + 0.50 * Double((stepIdx % 4)) / 3.0

                    // Warm ocarina / flute melody every quarter note (or upbeat jig)
                    let mel = chase ? chaseMelody : calmMelody
                    if beat % 2 == 0 || (chase && beat == 3) {
                        let mIdx = ((stepIdx / 2) + (chase && beat == 3 ? 1 : 0)) % mel.count
                        leadTargetFreq = midiToHz(mel[mIdx] + (frozen ? 12 : 0))
                        leadEnv = title ? 0.32 : 0.46
                    }
                    // Soft wood-drum pulse & gentle shaker
                    if !title && (beat == 0 || beat == 4) { drumEnv = 0.48; drumPhase = 0 }
                    if !title && (beat % 2 == 1) { shakeEnv = 0.14 }
                }

                // Bass synthesis (pure sine + warm soft 2nd harmonic)
                bassPhase += bassFreq * dt
                if bassPhase >= 1.0 { bassPhase -= 1.0 }
                bassEnv *= exp(-dt * 4.8)
                let bass = (sin(bassPhase * twoPi) * 0.80 + sin(bassPhase * twoPi * 2.0) * 0.20 * bassEnv) * bassEnv * 0.16

                // Fingerpicked harp/guitar arpeggio
                arpPhase += arpFreq * dt
                if arpPhase >= 1.0 { arpPhase -= 1.0 }
                arpEnv *= exp(-dt * 6.5)
                let arp = (sin(arpPhase * twoPi) * 0.72 + sin(arpPhase * twoPi * 2.0) * 0.20 + sin(arpPhase * twoPi * 3.0) * 0.08) * arpEnv * 0.095

                // Mellow flute / ocarina lead with gentle portamento + 5.2 Hz vibrato
                leadFreq += (leadTargetFreq - leadFreq) * min(1.0, dt * 28.0)
                vibPhase += 5.2 * dt
                if vibPhase >= 1.0 { vibPhase -= 1.0 }
                let vib = 1.0 + 0.0045 * sin(vibPhase * twoPi)
                leadPhase += leadFreq * vib * dt
                if leadPhase >= 1.0 { leadPhase -= 1.0 }
                leadEnv *= exp(-dt * 2.6)
                let lead = (sin(leadPhase * twoPi) * 0.84 + sin(leadPhase * twoPi * 2.0) * 0.16) * leadEnv * 0.09

                // Soft woody body-drum + heavily low-passed shaker brush
                var drum = 0.0
                if drumEnv > 0.001 {
                    let df = 58.0 + 95.0 * drumEnv
                    drumPhase += df * dt
                    if drumPhase >= 1.0 { drumPhase -= 1.0 }
                    drumEnv *= exp(-dt * 18.0)
                    drum = sin(drumPhase * twoPi) * drumEnv * 0.14
                }
                var shake = 0.0
                if shakeEnv > 0.001 {
                    noiseState = noiseState &* 1664525 &+ 1013904223
                    let raw = (Double((noiseState >> 16) & 0xFFFF) / 32767.5) - 1.0
                    noiseFilt += (raw - noiseFilt) * 0.28
                    shakeEnv *= exp(-dt * 32.0)
                    shake = (raw - noiseFilt) * shakeEnv * 0.045
                }

                let mL = bass + drum + arp * (1.0 - arpPan) * 1.4 + lead * 0.56 + shake * 0.65
                let mR = bass + drum + arp * arpPan * 1.4 + lead * 0.44 + shake * 0.35
                dryL += mL
                dryR += mR
                revL += mL * 0.28
                revR += mR * 0.28
            }

            // -------- 3. Warm Cross-Fed Low-Pass Stereo Hall Reverb
            let rdL = Double(delayL[dIdxL])
            let rdR = Double(delayR[dIdxR])
            lpL += (rdL - lpL) * 0.24
            lpR += (rdR - lpR) * 0.24
            delayL[dIdxL] = Float(max(-1.0, min(1.0, revL + lpR * 0.38)))
            delayR[dIdxR] = Float(max(-1.0, min(1.0, revR + lpL * 0.38)))
            dIdxL = (dIdxL + 1) % delayL.count
            dIdxR = (dIdxR + 1) % delayR.count

            let outSampleL = dryL + lpL * 0.46
            let outSampleR = dryR + lpR * 0.46
            left[i] = Float(max(-0.75, min(0.75, outSampleL)))
            right[i] = Float(max(-0.75, min(0.75, outSampleR)))
        }
    }
}
