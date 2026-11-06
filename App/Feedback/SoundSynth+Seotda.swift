import Foundation

extension SoundSynth {
    /// 종이 마찰·칩 공진·짧은 음계를 결정적으로 합성한다. 외부 녹음은 쓰지 않는다.
    static func seotda(_ sound: SeotdaSound) -> [Float] {
        if let shared = sound.shared { return hwatu(shared) }
        switch sound {
        case .deal: return seotdaContact(0.07, frequency: 2_100, peak: 0.29, taps: [0], seed: 503)
        case .chipsLight: return seotdaContact(0.12, frequency: 1_650, peak: 0.36, taps: [0, 0.027], seed: 509)
        case .chipsMedium: return seotdaContact(0.17, frequency: 1_050, peak: 0.48, taps: [0, 0.025, 0.055], seed: 521)
        case .chipsHeavy: return seotdaContact(0.23, frequency: 620, peak: 0.62, taps: [0, 0.03, 0.06, 0.09], seed: 523)
        case .fold: return seotdaContact(0.11, frequency: 330, peak: 0.26, taps: [0, 0.025], seed: 541)
        case .sweep: return seotdaContact(0.38, frequency: 880, peak: 0.53, taps: [0, 0.04, 0.09, 0.15, 0.22], seed: 547)
        // 가벼운 칩 조각이 멀어지는 소멸음과 두 번 또렷이 내려앉는 반환음을 구분한다.
        case .vanished: return seotdaContact(0.42, frequency: 2_650, peak: 0.32, taps: [0, 0.018, 0.065, 0.14, 0.25], seed: 557)
        case .refunded: return seotdaChime([659.25, 523.25], spacing: 0.13, decay: 0.18, peak: 0.42)
        case .tension: return seotdaChime([196, 207.65], spacing: 0.11, decay: 0.20, peak: 0.25)
        case .kkeut: return seotdaChime([392], spacing: 0.05, decay: 0.14, peak: 0.28)
        case .named: return seotdaChime([440, 554.37], spacing: 0.05, decay: 0.16, peak: 0.40)
        case .ttaeng: return seotdaChime([523.25, 659.25, 783.99], spacing: 0.05, decay: 0.20, peak: 0.55)
        case .gwang: return seotdaChime([523.25, 783.99, 1_046.5, 1_318.51], spacing: 0.055, decay: 0.26, peak: 0.78)
        case .catchHand: return seotdaChime([880, 349.23, 1_046.5], spacing: 0.075, decay: 0.20, peak: 0.68)
        case .rematch: return seotdaChime([440, 587.33, 440], spacing: 0.095, decay: 0.16, peak: 0.44)
        case .flip, .win, .lose: return []
        }
    }

    private static func seotdaContact(_ duration: Double, frequency: Float, peak: Float, taps: [Float], seed: UInt64) -> [Float] {
        var rng = LCG(seed: seed)
        var body = Resonator(frequency: frequency, q: 8)
        var edge = Resonator(frequency: frequency * 2.7, q: 4)
        let count = Int(duration * sampleRate)
        let wave: [Float] = (0..<count).map { index in
            let time = Float(index) / Float(sampleRate)
            let envelope = taps.reduce(Float(0)) { total, tap in
                total + (time >= tap ? exp(-(time - tap) * 190) : 0)
            }
            let noise = (rng.nextFloat() * 2 - 1) * envelope
            let fade = min(1, Float(count - 1 - index) / 220)
            return (body.run(noise) + edge.run(noise) * 0.4) * min(1, time * 1_000) * fade
        }
        return normalized(wave, peak: peak)
    }

    private static func seotdaChime(_ notes: [Float], spacing: Double, decay: Double, peak: Float) -> [Float] {
        let count = Int((Double(notes.count - 1) * spacing + decay) * sampleRate)
        let wave: [Float] = (0..<count).map { index in
            let time = Double(index) / sampleRate
            return notes.enumerated().reduce(Float(0)) { total, note in
                let age = time - Double(note.offset) * spacing
                guard age >= 0, age < decay else { return total }
                let t = Float(age)
                let envelope = Float(min(1, age / 0.006) * min(1, (decay - age) / 0.012)) * exp(-t * 15)
                let phase = 2 * Float.pi * note.element * t
                return total + (sin(phase) + sin(phase * 3) * 0.12) * envelope
            }
        }
        return normalized(wave, peak: peak)
    }
}
