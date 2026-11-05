import Foundation
import Testing
@testable import YachtDice

@Suite("화투 공용 소리", .serialized)
struct HwatuSoundTests {
    @Test("모든 화투 소리는 짧고 유효한 표본을 만들며 서로 다르다")
    func 모든_효과음의_표본을_검증한다() {
        let waves = HwatuSound.allCases.map { SoundSynth.hwatu($0) }
        for (index, samples) in waves.enumerated() {
            #expect(!samples.isEmpty, "\(HwatuSound.allCases[index]) 표본이 비었다")
            #expect(samples.count <= Int(SoundSynth.sampleRate * 0.45))
            #expect(samples.allSatisfy { $0.isFinite && abs($0) <= 0.86 })
            #expect((samples.map(abs).max() ?? 0) > 0.05)
            #expect(samples == SoundSynth.hwatu(HwatuSound.allCases[index]), "같은 소리는 같은 파형이다")
            for other in waves.dropFirst(index + 1) { #expect(samples != other, "서로 다른 효과음이 같은 파형이다") }
        }
    }

    @Test("폭탄은 한 장을 내리치는 소리보다 크게 난다")
    func 폭탄의_세기를_높인다() {
        let slap = SoundSynth.hwatu(.slap)
        let bomb = SoundSynth.hwatu(.bomb)
        #expect((bomb.map(abs).max() ?? 0) > (slap.map(abs).max() ?? 0) * 1.3)
        let slapEnergy = slap.reduce(Float(0)) { $0 + $1 * $1 }
        let bombEnergy = bomb.reduce(Float(0)) { $0 + $1 * $1 }
        #expect(bombEnergy > slapEnergy)
    }

    @Test("실제 소리 설정을 끄면 출력하지 않고 다시 켜면 다음 소리만 출력한다")
    @MainActor
    func 소리_설정을_매번_확인한다() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FeedbackSettings.soundKey)
        defer {
            if let previous { defaults.set(previous, forKey: FeedbackSettings.soundKey) }
            else { defaults.removeObject(forKey: FeedbackSettings.soundKey) }
        }
        var output: [HwatuSound] = []
        defaults.set(false, forKey: FeedbackSettings.soundKey)
        for sound in HwatuSound.allCases { HwatuSounds.play(sound) { output.append($0) } }
        #expect(output.isEmpty)
        defaults.set(true, forKey: FeedbackSettings.soundKey)
        HwatuSounds.play(.slap) { output.append($0) }
        #expect(output == [.slap])
        defaults.set(false, forKey: FeedbackSettings.soundKey)
        HwatuSounds.play(.win) { output.append($0) }
        #expect(output == [.slap])
    }
}
