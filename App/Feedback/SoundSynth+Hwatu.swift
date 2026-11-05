import Foundation

extension SoundSynth {
    /// 화투의 얇은 충격·마찰과 판의 짧은 신호를 합성한다. 파일과 게임 규칙에 의존하지 않는다.
    static func hwatu(_ sound: HwatuSound) -> [Float] {
        switch sound {
        case .slap:
            hwatuImpact(seconds: 0.075, wood: 950, edge: 3_400, peak: 0.52, seed: 401)
        case .bomb:
            hwatuImpact(seconds: 0.10, wood: 680, edge: 2_800, peak: 0.82, seed: 409, taps: [0, 0.008, 0.016])
        case .flip:
            hwatuImpact(seconds: 0.055, wood: 1_700, edge: 4_800, peak: 0.36, seed: 419)
        case .capture:
            hwatuImpact(seconds: 0.105, wood: 1_200, edge: 2_400, peak: 0.42, seed: 421, taps: [0, 0.028])
        case .ppeok:
            hwatuImpact(seconds: 0.12, wood: 250, edge: 900, peak: 0.50, seed: 431)
        case .jjok:
            hwatuImpact(seconds: 0.095, wood: 1_800, edge: 4_200, peak: 0.46, seed: 433, taps: [0, 0.022])
        case .ttadak:
            hwatuImpact(seconds: 0.13, wood: 1_000, edge: 3_600, peak: 0.54, seed: 439, taps: [0, 0.045])
        case .sweep:
            hwatuImpact(seconds: 0.14, wood: 700, edge: 2_200, peak: 0.45, seed: 443, taps: [0, 0.014, 0.030, 0.050])
        case .steal:
            hwatuImpact(seconds: 0.065, wood: 2_100, edge: 4_300, peak: 0.34, seed: 449)
        case .shake:
            hwatuImpact(seconds: 0.14, wood: 1_400, edge: 3_200, peak: 0.40, seed: 457, taps: [0, 0.025, 0.050])
        case .go:
            hwatuNotes([523.25, 659.25, 783.99], spacing: 0.055, sustain: 0.11, peak: 0.48)
        case .stop:
            hwatuNotes([523.25, 392], spacing: 0.04, sustain: 0.075, peak: 0.44)
        case .win:
            hwatuNotes([659.25, 783.99, 1_046.5], spacing: 0.07, sustain: 0.17, peak: 0.56)
        case .lose:
            hwatuNotes([392, 329.63, 261.63], spacing: 0.06, sustain: 0.15, peak: 0.42)
        case .draw:
            hwatuNotes([392, 392], spacing: 0.08, sustain: 0.12, peak: 0.42)
        case .chongtong:
            hwatuNotes([523.25, 659.25, 783.99, 1_046.5], spacing: 0.06, sustain: 0.17, peak: 0.60)
        }
    }

    /// 얇은 패의 모서리와 바닥 울림을 섞는다. 폭탄과 겹친 패는 짧은 충격을 여러 번 포갠다.
    private static func hwatuImpact(seconds: Double, wood: Float, edge: Float, peak: Float,
                                    seed: UInt64, taps: [Float] = [0]) -> [Float] {
        var rng = LCG(seed: seed)
        var body = Resonator(frequency: wood, q: 5)
        var rim = Resonator(frequency: edge, q: 3)
        var low = Resonator(frequency: wood / 4, q: 2)
        let count = Int(seconds * sampleRate)
        var samples = [Float]()
        samples.reserveCapacity(count)
        for index in 0..<count {
            let t = Float(index) / Float(sampleRate)
            let excitation = taps.reduce(Float(0)) { value, start in
                let age = t - start
                return value + (age >= 0 ? exp(-age * 430) : 0)
            }
            let noise = (rng.nextFloat() * 2 - 1) * excitation
            let contact = body.run(noise) + rim.run(noise) * 0.65 + low.run(noise) * 0.35
            let attack = min(1, t / 0.001)
            let release = min(1, Float(count - 1 - index) / Float(sampleRate * 0.005))
            samples.append(contact * attack * release)
        }
        return normalized(samples, peak: peak)
    }

    /// 짧은 음계를 부드럽게 감쇠해 고·스톱·판 종료를 구분한다.
    private static func hwatuNotes(_ frequencies: [Float], spacing: Double, sustain: Double, peak: Float) -> [Float] {
        let duration = sustain + spacing * Double(frequencies.count - 1)
        let count = Int(duration * sampleRate)
        var samples = [Float]()
        samples.reserveCapacity(count)
        for index in 0..<count {
            let time = Double(index) / sampleRate
            var value: Float = 0
            for (note, frequency) in frequencies.enumerated() {
                let age = time - Double(note) * spacing
                guard age >= 0, age < sustain else { continue }
                let t = Float(age)
                let envelope = Float(min(1, age / 0.003) * min(1, (sustain - age) / 0.008)) * exp(-t * 22)
                let phase = 2 * Float.pi * frequency * t
                value += (sin(phase) + 0.18 * sin(phase * 2)) * envelope
            }
            samples.append(value)
        }
        return normalized(samples, peak: peak)
    }
}
