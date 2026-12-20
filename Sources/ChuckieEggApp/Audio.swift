import AVFoundation
import ChuckieEggCore
import Foundation

/// Dual-mode stereo audio engine (44.1 kHz):
///   - In HI-RES mode (F12 on): ZERO square waves! Warm, lower-key acoustic/storybook synthesis:
///     plucked upright bass, felt-piano / mellow Rhodes chord pad, nylon-string guitar arpeggios,
///     deep woody marimba & mellow low-flute lead, soft rounded wood-drum, master warm low-pass
///     filter (~1,700 Hz), and dark lush stereo hall reverb.
///   - In BBC MICRO mode (F12 off): authentic 1983 TI SN76489 chip SFX.
///   - Music (`F4` toggle): calm C-major storybook groove (or warm A-minor chase when duck loose).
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
        case warmPluck     // cello / nylon pluck: soft sine + gentle decaying 2nd/3rd harmonic
        case marimba       // deep hollow wood resonance
        case celesta       // mellow rounded bell chime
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
        var pan: Double = 0.5
        var wave: WaveKind
        var attack: Double = 0.004
        var reverbSend: Double = 0.25
    }

    private var voices: [Voice] = []
    private var pendingVoices: [Voice] = []
    private var clearVoicesPending = false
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

    // Deep plucked upright bass (MIDI 36-48, ~65-131 Hz)
    private var bassPhase = 0.0
    private var bassFreq = 65.41
    private var bassEnv = 0.0

    // Warm sustained felt-piano / mellow Rhodes chord pad (3-note voicing)
    private var padPhases: (Double, Double, Double) = (0, 0, 0)
    private var padFreqs: (Double, Double, Double) = (130.81, 164.81, 196.00)
    private var padEnv = 0.0

    // Nylon-string classical guitar arpeggios (MIDI 48-64)
    private var arpPhase = 0.0
    private var arpFreq = 196.0
    private var arpEnv = 0.0
    private var arpPan = 0.5

    // Mellow low-flute / woody marimba melody (down a full octave: MIDI 55-69)
    private var leadPhase = 0.0
    private var leadFreq = 261.63
    private var leadTargetFreq = 261.63
    private var leadEnv = 0.0
    private var vibPhase = 0.0

    // Soft rounded wood-drum & muffled brush
    private var drumPhase = 0.0
    private var drumEnv = 0.0
    private var brushEnv = 0.0
    private var noiseState: UInt32 = 0x5A3C_9E17
    private var brushLP = 0.0

    // Master warm 1-pole low-pass filter on the music bus (~1,700 Hz)
    private var musLPL = 0.0
    private var musLPR = 0.0

    // Darker, lush cross-fed stereo hall reverb
    private var delayL = [Float](repeating: 0, count: 10_584) // ~240 ms
    private var delayR = [Float](repeating: 0, count: 14_332) // ~325 ms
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
        engine.mainMixerNode.outputVolume = 0.54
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
        if pendingVoices.count > 64 {
            pendingVoices.removeFirst(pendingVoices.count - 64)
        }
    }

    // ---------------- Warm, Lower-Key 2027 Acoustic SFX (ZERO square waves!) ----------------

    private func appendHiRes(_ ev: AudioEvent) {
        switch ev {
        case .step:
            stepToggle.toggle()
            let f = stepToggle ? 148.0 : 134.0
            pendingVoices.append(Voice(freq: f, endFreq: 72.0, duration: 0.036, amp: 0.10, pan: stepToggle ? 0.45 : 0.55, wave: .sine, attack: 0.003, reverbSend: 0.10))
        case .ladder:
            ladderToggle.toggle()
            let f = ladderToggle ? 330.0 : 392.0
            pendingVoices.append(Voice(freq: f, endFreq: f * 0.96, duration: 0.052, amp: 0.12, pan: ladderToggle ? 0.43 : 0.57, wave: .marimba, attack: 0.002, reverbSend: 0.18))
        case .jump(let p):
            let hz = bbcPitchToHz(p) * 0.88
            pendingVoices.append(Voice(freq: hz, endFreq: hz * 1.12, duration: 0.062, amp: 0.085, pan: 0.5, wave: .warmPluck, attack: 0.007, reverbSend: 0.22))
        case .fall(let p):
            let hz = bbcPitchToHz(p) * 0.80
            pendingVoices.append(Voice(freq: hz, endFreq: max(95, hz * 0.84), duration: 0.062, amp: 0.075, pan: 0.5, wave: .sine, attack: 0.007, reverbSend: 0.20))
        case .egg:
            // Warm ascending C-major celesta triad (C5 - E5 - G5 - C6)
            let notes = [72, 76, 79, 84]
            for (i, m) in notes.enumerated() {
                let hz = midiToHz(m)
                pendingVoices.append(Voice(freq: hz, endFreq: hz, duration: 0.34 + Double(i) * 0.05, amp: 0.14, delay: Double(i) * 0.036, pan: 0.36 + Double(i) * 0.09, wave: .celesta, attack: 0.004, reverbSend: 0.46))
            }
        case .grain:
            // Mellow warm wooden chime (C4 - G4 - D5)
            let notes = [60, 67, 74]
            for (i, m) in notes.enumerated() {
                let hz = midiToHz(m)
                pendingVoices.append(Voice(freq: hz, endFreq: hz, duration: 0.42, amp: 0.13, delay: Double(i) * 0.032, pan: 0.32 + Double(i) * 0.18, wave: .celesta, attack: 0.006, reverbSend: 0.50))
            }
        case .bonusTick:
            pendingVoices.append(Voice(freq: 523.25, endFreq: 523.25, duration: 0.058, amp: 0.09, pan: 0.5, wave: .marimba, attack: 0.002, reverbSend: 0.24))
        case .extraLife:
            // Warm harp fanfare arpeggio (C4 - E4 - G4 - B4 - C5)
            let chord = [60, 64, 67, 71, 72]
            for (i, m) in chord.enumerated() {
                let hz = midiToHz(m)
                pendingVoices.append(Voice(freq: hz, endFreq: hz, duration: 0.58, amp: 0.15, delay: Double(i) * 0.062, pan: 0.28 + Double(i) * 0.11, wave: .warmPluck, attack: 0.005, reverbSend: 0.54))
            }
        case .deadTune:
            // Exact 16-note 1983 melody arranged for warm cello + deep marimba
            clearVoicesPending = true
            pendingVoices.removeAll(keepingCapacity: true)
            var offset = 0.0
            for (i, n) in ChuckieData.deadTuneNotes.enumerated() {
                let dur = max(0.09, Double(n.duration) * 0.055)
                let hz = bbcPitchToHz(n.pitch + 36)
                let pan = 0.38 + 0.24 * sin(Double(i) * 0.7)
                pendingVoices.append(Voice(freq: hz, endFreq: hz * 0.992, duration: dur * 1.45, amp: 0.19, delay: offset, pan: pan, wave: .warmPluck, attack: 0.006, reverbSend: 0.48))
                pendingVoices.append(Voice(freq: hz * 0.5, endFreq: hz * 0.496, duration: dur * 1.35, amp: 0.13, delay: offset, pan: 1.0 - pan, wave: .marimba, attack: 0.004, reverbSend: 0.34))
                offset += dur + 0.014
            }
        }
    }

    // ---------------- Authentic 1983 BBC Micro SN76489 Chip SFX ----------------

    private func appendBBC(_ ev: AudioEvent) {
        switch ev {
        case .step:
            pendingVoices.append(Voice(freq: 290, endFreq: 180, duration: 0.032, amp: 0.13, wave: .square, reverbSend: 0))
        case .ladder:
            pendingVoices.append(Voice(freq: 520, endFreq: 680, duration: 0.036, amp: 0.13, wave: .square, reverbSend: 0))
        case .jump(let p):
            let hz = bbcPitchToHz(p)
            pendingVoices.append(Voice(freq: hz, endFreq: hz * 1.12, duration: 0.04, amp: 0.12, wave: .square, reverbSend: 0))
        case .fall(let p):
            let hz = bbcPitchToHz(p)
            pendingVoices.append(Voice(freq: hz, endFreq: hz * 0.85, duration: 0.04, amp: 0.12, wave: .square, reverbSend: 0))
        case .egg:
            pendingVoices.append(Voice(freq: 780, endFreq: 1520, duration: 0.11, amp: 0.19, wave: .square, reverbSend: 0))
        case .grain:
            pendingVoices.append(Voice(freq: 620, endFreq: 980, duration: 0.09, amp: 0.17, wave: .square, reverbSend: 0))
        case .bonusTick:
            pendingVoices.append(Voice(freq: 1040, endFreq: 1040, duration: 0.035, amp: 0.14, wave: .square, reverbSend: 0))
        case .extraLife:
            pendingVoices.append(Voice(freq: 659, endFreq: 659, duration: 0.08, amp: 0.19, delay: 0.00, wave: .square, reverbSend: 0))
            pendingVoices.append(Voice(freq: 880, endFreq: 880, duration: 0.08, amp: 0.19, delay: 0.08, wave: .square, reverbSend: 0))
            pendingVoices.append(Voice(freq: 1318, endFreq: 1318, duration: 0.16, amp: 0.21, delay: 0.16, wave: .square, reverbSend: 0))
        case .deadTune:
            clearVoicesPending = true
            pendingVoices.removeAll(keepingCapacity: true)
            var offset = 0.0
            for n in ChuckieData.deadTuneNotes {
                let dur = max(0.04, Double(n.duration) * 0.045)
                let hz = bbcPitchToHz(n.pitch + 60)
                pendingVoices.append(Voice(freq: hz, endFreq: hz * 0.96, duration: dur, amp: 0.19, delay: offset, wave: .square, reverbSend: 0))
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
        let shouldClear = clearVoicesPending
        clearVoicesPending = false
        var incoming = [Voice]()
        if !pendingVoices.isEmpty {
            incoming = pendingVoices
            pendingVoices.removeAll(keepingCapacity: true)
        }
        lock.unlock()

        if shouldClear {
            voices.removeAll(keepingCapacity: true)
        }
        if !incoming.isEmpty {
            voices.append(contentsOf: incoming)
        }

        let dt = 1.0 / sampleRate
        let twoPi = 2.0 * Double.pi
        // Warm 1-pole low-pass coefficient on music bus (~1,700 Hz cutoff at 44.1 kHz)
        let musLPAlpha = 0.216

        // Warm C-major chord progression (MIDI 48-60 bass/pad register)
        let calmChords: [[Int]] = [
            [48, 52, 55, 60], // C major
            [45, 48, 52, 57], // A minor
            [41, 45, 48, 53], // F major
            [43, 47, 50, 55], // G major
        ]
        // Deep warm A-minor chase progression (when Mother Duck loose or timer low)
        let chaseChords: [[Int]] = [
            [45, 48, 52, 57], // A minor
            [41, 45, 48, 53], // F major
            [43, 47, 50, 55], // G major
            [40, 44, 47, 52], // E major
        ]
        // Full-octave lower mellow melody (MIDI 55-69, ~196-440 Hz)
        let calmMelody: [Int] = [
            67, 64, 60, 62,  64, 60, 57, 60,
            65, 64, 60, 59,  60, 62, 64, 62,
            64, 67, 69, 67,  64, 62, 60, 57,
            55, 59, 62, 64,  62, 60, 59, 60,
        ]
        let chaseMelody: [Int] = [
            64, 67, 69, 67,  64, 62, 60, 62,
            65, 64, 60, 57,  60, 62, 64, 60,
            62, 65, 67, 65,  62, 60, 59, 55,
            59, 62, 64, 62,  60, 59, 57, 55,
        ]

        for i in 0..<count {
            var dryL = 0.0, dryR = 0.0
            var revL = 0.0, revR = 0.0

            // -------- 1. SFX Voices
            if sfxOn {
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
                        dec = exp(-t * 3.4)
                        let hDecay = exp(-t * 8.0)
                        sample = sin(p * twoPi) * 0.80 + sin(p * twoPi * 2.0) * 0.16 * hDecay + sin(p * twoPi * 3.0) * 0.04 * hDecay
                    case .marimba:
                        dec = exp(-t * 4.8)
                        sample = sin(p * twoPi) * 0.86 + sin(p * twoPi * 3.98) * 0.14 * exp(-t * 16.0)
                    case .celesta:
                        dec = exp(-t * 3.0)
                        sample = sin(p * twoPi) * 0.82 + sin(p * twoPi * 2.0) * 0.14 * exp(-t * 5.8) + sin(p * twoPi * 3.0) * 0.04 * exp(-t * 10.0)
                    case .square:
                        dec = 1.0 - t
                        sample = p < 0.5 ? 1.0 : -1.0
                    }

                    let v = sample * voices[idx].amp * att * dec
                    let gR = voices[idx].pan
                    let gL = 1.0 - gR
                    dryL += v * gL * 1.35
                    dryR += v * gR * 1.35
                    revL += v * gL * voices[idx].reverbSend
                    revR += v * gR * voices[idx].reverbSend

                    voices[idx].elapsed += dt
                    idx -= 1
                }
            }

            // -------- 2. Lower-Key, Warm Felt-Piano & Acoustic Music (`F4`, zero square waves!)
            if musOn {
                // Slows gently to 86 BPM when clock frozen (NO octave jump!)
                let bpm = frozen ? 86.0 : (chase ? 122.0 : (title ? 88.0 : 108.0))
                let stepDur = 60.0 / (bpm * 2.0)
                musicTime += dt
                let stepIdx = Int(musicTime / stepDur)

                if stepIdx != lastStep {
                    lastStep = stepIdx
                    let bar = (stepIdx / 8) % 4
                    let beat = stepIdx % 8
                    let chord = (chase ? chaseChords : calmChords)[bar]

                    // Warm sustained felt-piano / mellow Rhodes pad on every bar downbeat
                    if beat == 0 {
                        padFreqs = (midiToHz(chord[0]), midiToHz(chord[1]), midiToHz(chord[2]))
                        padEnv = title ? 0.52 : 0.62
                    }
                    // Deep velvety upright bass (MIDI 36-48)
                    if beat == 0 || beat == 4 {
                        bassFreq = midiToHz(chord[beat == 0 ? 0 : 2] - 12)
                        bassEnv = title ? 0.48 : 0.72
                    }
                    // Warm nylon-string classical guitar arpeggio (down an octave)
                    let arpIdx = [0, 1, 2, 3, 2, 1, 3, 2][beat]
                    arpFreq = midiToHz(chord[arpIdx])
                    arpEnv = title ? 0.28 : 0.34
                    arpPan = 0.28 + 0.44 * Double((stepIdx % 4)) / 3.0

                    // Deep mellow flute / marimba melody (MIDI 55-69)
                    let mel = chase ? chaseMelody : calmMelody
                    if beat % 2 == 0 || (chase && beat == 3) {
                        let mIdx = ((stepIdx / 2) + (chase && beat == 3 ? 1 : 0)) % mel.count
                        leadTargetFreq = midiToHz(mel[mIdx])
                        leadEnv = title ? 0.34 : 0.44
                    }
                    // Soft rounded wood-drum & ultra-muffled brush
                    if !title && (beat == 0 || beat == 4) { drumEnv = 0.46; drumPhase = 0 }
                    if !title && (beat % 2 == 1) { brushEnv = 0.14 }
                }

                // Deep upright bass (pure sine + very warm subtle 2nd harmonic)
                bassPhase += bassFreq * dt
                if bassPhase >= 1.0 { bassPhase -= 1.0 }
                bassEnv *= exp(-dt * 3.8)
                let bass = (sin(bassPhase * twoPi) * 0.88 + sin(bassPhase * twoPi * 2.0) * 0.12 * bassEnv) * bassEnv * 0.20

                // Felt-piano / mellow Rhodes chord pad (soft stereo spread)
                padPhases.0 += padFreqs.0 * dt
                padPhases.1 += padFreqs.1 * dt
                padPhases.2 += padFreqs.2 * dt
                if padPhases.0 >= 1.0 { padPhases.0 -= 1.0 }
                if padPhases.1 >= 1.0 { padPhases.1 -= 1.0 }
                if padPhases.2 >= 1.0 { padPhases.2 -= 1.0 }
                padEnv *= exp(-dt * 1.15)
                let padL = (sin(padPhases.0 * twoPi) * 0.46 + sin(padPhases.1 * twoPi) * 0.34 + sin(padPhases.2 * twoPi) * 0.20) * padEnv * 0.085
                let padR = (sin(padPhases.0 * twoPi) * 0.38 + sin(padPhases.1 * twoPi) * 0.26 + sin(padPhases.2 * twoPi) * 0.36) * padEnv * 0.085

                // Warm nylon-string guitar arpeggio
                arpPhase += arpFreq * dt
                if arpPhase >= 1.0 { arpPhase -= 1.0 }
                arpEnv *= exp(-dt * 5.8)
                let arp = (sin(arpPhase * twoPi) * 0.84 + sin(arpPhase * twoPi * 2.0) * 0.16 * arpEnv) * arpEnv * 0.088

                // Deep mellow flute / woody marimba lead with slow gentle vibrato
                leadFreq += (leadTargetFreq - leadFreq) * min(1.0, dt * 22.0)
                vibPhase += 4.6 * dt
                if vibPhase >= 1.0 { vibPhase -= 1.0 }
                let vib = 1.0 + 0.0038 * sin(vibPhase * twoPi)
                leadPhase += leadFreq * vib * dt
                if leadPhase >= 1.0 { leadPhase -= 1.0 }
                leadEnv *= exp(-dt * 2.4)
                let lead = (sin(leadPhase * twoPi) * 0.90 + sin(leadPhase * twoPi * 2.0) * 0.10) * leadEnv * 0.095

                // Soft rounded wood-drum (48-82 Hz) & muffled warm brush
                var drum = 0.0
                if drumEnv > 0.001 {
                    let df = 48.0 + 52.0 * drumEnv
                    drumPhase += df * dt
                    if drumPhase >= 1.0 { drumPhase -= 1.0 }
                    drumEnv *= exp(-dt * 16.0)
                    drum = sin(drumPhase * twoPi) * drumEnv * 0.15
                }
                var brush = 0.0
                if brushEnv > 0.001 {
                    noiseState = noiseState &* 1664525 &+ 1013904223
                    let raw = (Double((noiseState >> 16) & 0xFFFF) / 32767.5) - 1.0
                    // Heavy low-pass so brush sounds like soft warm fabric, zero hiss
                    brushLP += (raw - brushLP) * 0.11
                    brushEnv *= exp(-dt * 26.0)
                    brush = brushLP * brushEnv * 0.055
                }

                // Master warm 1-pole low-pass filter on the entire music bus (~1,700 Hz)
                let rawML = bass + drum + padL + arp * (1.0 - arpPan) * 1.35 + lead * 0.54 + brush * 0.6
                let rawMR = bass + drum + padR + arp * arpPan * 1.35 + lead * 0.46 + brush * 0.4
                musLPL += (rawML - musLPL) * musLPAlpha
                musLPR += (rawMR - musLPR) * musLPAlpha
                dryL += musLPL
                dryR += musLPR
                revL += musLPL * 0.34
                revR += musLPR * 0.34
            }

            // -------- 3. Darker, Lush Cross-Fed Stereo Hall Reverb
            let rdL = Double(delayL[dIdxL])
            let rdR = Double(delayR[dIdxR])
            lpL += (rdL - lpL) * 0.13
            lpR += (rdR - lpR) * 0.13
            delayL[dIdxL] = Float(max(-1.0, min(1.0, revL + lpR * 0.40)))
            delayR[dIdxR] = Float(max(-1.0, min(1.0, revR + lpL * 0.40)))
            dIdxL = (dIdxL + 1) % delayL.count
            dIdxR = (dIdxR + 1) % delayR.count

            let outSampleL = dryL + lpL * 0.50
            let outSampleR = dryR + lpR * 0.50
            left[i] = Float(max(-0.75, min(0.75, outSampleL)))
            right[i] = Float(max(-0.75, min(0.75, outSampleR)))
        }
    }
}
