import Foundation

enum AppleSound: String, CaseIterable, Sendable {
    case clear2, clear34, clear5, tick, tick3, start, timeUp, noMoves, win, lose
}

extension SoundSynth {
    /// 시안의 sounds.js와 같이 시간은 ms, 주파수는 Hz로 쓴다.
    static func apple(_ sound: AppleSound) -> [Float] {
        func make(_ ms: Double, peak: Double, mix: (inout ApplePCM) -> Void) -> [Float] {
            var pcm = ApplePCM(ms)
            mix(&pcm)
            // 시안은 각 성분을 섞을 때마다 Float32로 저장하고 최대 진폭은 Double로 맞춘다.
            let maximum = pcm.samples.reduce(0.0) { max($0, abs(Double($1))) }
            guard maximum > 0 else { return pcm.samples }
            return pcm.samples.map { Float(Double($0) / maximum * peak) }
        }

        switch sound {
        // 세트 A ‘과즙 톡’
        case .clear2:
            return make(100, peak: 0.42) { $0.drop(0, 587, 1) }
        case .clear34:
            return make(120, peak: 0.45) { pcm in
                pcm.drop(0, 659, 1)
                pcm.drop(37, 880, 0.38)
            }
        case .clear5:
            return make(140, peak: 0.48) { pcm in
                pcm.drop(0, 784, 1)
                pcm.drop(37, 988, 0.38)
                pcm.drop(70, 1175, 0.27)
            }
        case .tick, .tick3:
            let hz: Double = sound == .tick3 ? 1120 : 840
            return make(40, peak: sound == .tick3 ? 0.34 : 0.31) { pcm in
                pcm.tone(0, pcm.ms, hz, hz * 0.65, 1, 7, 1)
                pcm.noise(0, 18, 1780, 4, 0.6, 6)
            }

        // 공통 효과음
        case .start, .win:
            let win = sound == .win
            return make(win ? 800 : 340, peak: win ? 0.52 : 0.46) { pcm in
                pcm.drop(0, 587, 0.95, 235)
                pcm.bell(76, 740, 0.83, 240)
                pcm.bell(155, 880, 1, win ? 290 : 185)
                if win {
                    pcm.bell(320, 1109, 0.8)
                    pcm.bell(425, 1175, 0.98)
                    pcm.wood(425, 587, 0.6)
                }
            }
        case .timeUp:
            return make(540, peak: 0.47) { pcm in
                pcm.bell(0, 880, 0.85)
                pcm.bell(135, 659, 0.85)
                pcm.bell(270, 587, 1)
            }
        case .noMoves:
            return make(430, peak: 0.44) { pcm in
                pcm.noise(0, 145, 2240, 1.5, 0.4, 3.5)
                pcm.wood(45, 392, 0.72)
                pcm.wood(122, 494, 0.84)
                pcm.wood(212, 294, 1)
            }
        case .lose:
            return make(460, peak: 0.40) { pcm in
                pcm.wood(0, 494, 0.85)
                pcm.bell(160, 370, 0.87)
                pcm.tone(164, 296, 185, 185, 0.38, 4, 6)
            }
        }
    }
}

private struct ApplePCM {
    let ms: Double
    var samples: [Float]
    private var seed: UInt32 = 173

    init(_ ms: Double) {
        self.ms = ms
        samples = Array(repeating: 0, count: Self.frames(ms))
    }

    private static func frames(_ ms: Double) -> Int {
        Int((ms * SoundSynth.sampleRate / 1000).rounded())
    }

    mutating func tone(_ at: Double, _ length: Double, _ from: Double, _ to: Double,
                       _ level: Double, _ decay: Double, _ attack: Double) {
        let start = Self.frames(at)
        let count = min(Self.frames(length), samples.count - start)
        let tail = Double(Self.frames(5))
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) * 1000 / SoundSynth.sampleRate
            let hz = to + (from - to) * exp(-t / 12)
            let envelope = min(1, t / attack, Double(count - 1 - i) / tail)
            let value = sin(phase) * level * exp(-decay * t / length) * envelope
            samples[start + i] = Float(Double(samples[start + i]) + value)
            phase += 2 * .pi * hz / SoundSynth.sampleRate
        }
    }

    mutating func noise(_ at: Double, _ length: Double, _ hz: Double, _ q: Double,
                        _ level: Double, _ decay: Double) {
        let start = Self.frames(at)
        let count = min(Self.frames(length), samples.count - start)
        let attack = Double(Self.frames(0.7)), tail = Double(Self.frames(3))
        let w = 2 * .pi * hz / SoundSynth.sampleRate
        let r = exp(-w / (2 * q)), a = 2 * r * cos(w)
        var y1 = 0.0, y2 = 0.0
        for i in 0..<count {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let random = Double(seed) / 4_294_967_296 * 2 - 1
            let x = random * exp(-decay * Double(i) / Double(count))
            let y = (1 - r) * x + a * y1 - r * r * y2
            y2 = y1
            y1 = y
            let envelope = min(1, Double(i) / attack, Double(count - 1 - i) / tail)
            samples[start + i] = Float(Double(samples[start + i]) + y * level * envelope)
        }
    }

    mutating func drop(_ at: Double, _ hz: Double, _ level: Double, _ length: Double? = nil) {
        let length = length ?? (ms - at)
        tone(at, length, hz * 0.56, hz, level, 4.6, 2.5)
        tone(at, length, hz * 1.12, hz * 2, level * 0.17, 8, 1.5)
        noise(at, 20, 1360, 4, level * 0.32, 6)
    }

    mutating func wood(_ at: Double, _ hz: Double, _ level: Double) {
        let length = ms - at
        tone(at, length, hz, hz, level, 5.4, 1.8)
        tone(at, length, hz * 3.93, hz * 3.93, level * 0.28, 14, 0.9)
        noise(at, 24, hz * 2.2, 6, level * 0.58, 5)
    }

    mutating func bell(_ at: Double, _ hz: Double, _ level: Double, _ length: Double? = nil) {
        let length = length ?? (ms - at)
        tone(at, length, hz, hz, level, 3.6, 4)
        tone(at, length, hz * 2.67, hz * 2.67, level * 0.16, 9, 1.5)
        tone(at, length, hz * 0.5, hz * 0.5, level * 0.28, 5, 5)
    }
}
