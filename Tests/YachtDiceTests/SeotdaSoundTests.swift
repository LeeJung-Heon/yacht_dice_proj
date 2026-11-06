import Foundation
import Testing
import GameCore
@testable import YachtDice

@Suite("섯다 소리", .serialized)
@MainActor
struct SeotdaSoundTests {
    @Test func 사건과_금액에_맞는_소리를_고른다() {
        let cases: [(Seotda.Event, SeotdaSound?)] = [
            (.ante(seats: [0, 1], amount: 10_000), .chipsLight),
            (.dealt(seat: 0), .deal),
            (.bet(seat: 0, move: .die, amount: 0), .fold),
            (.bet(seat: 1, move: .check, amount: 0), nil),
            (.bet(seat: 0, move: .call, amount: 10_000), .chipsLight),
            (.bet(seat: 0, move: .ttadang, amount: 40_000), .chipsMedium),
            (.bet(seat: 0, move: .half, amount: 100_000), .chipsHeavy),
            (.secondRound, .tension), (.uncontested(seat: 1), nil),
            (.won(seat: 1, pot: 30_000), .sweep),
            (.rematch(seats: [0, 1], reason: .gusa), .rematch),
            (.stoodUp(seat: 1), .fold), (.matchOver(winner: 0), .win),
            // 내가 일어나는 순간이 내 경기의 끝이므로 진 소리는 거기서 한 번 나고, 남이 이긴 경기 끝은 소리가 없다.
            (.stoodUp(seat: 0), .lose), (.matchOver(winner: 1), nil)
        ]
        for (event, expected) in cases { #expect(SeotdaSounds.sound(for: event, mySeat: 0) == expected) }
    }

    @Test func 소멸과_반환은_서로_다른_전용_합성음을_낸다() throws {
        let vanished = try #require(SeotdaSounds.sound(for: .vanished(amount: 30_000), mySeat: 0))
        let refunded = try #require(SeotdaSounds.sound(for: .refunded(seat: 2, amount: 30_000), mySeat: 0))
        #expect(vanished.rawValue == "vanished")
        #expect(refunded.rawValue == "refunded")
        #expect(vanished.shared == nil && refunded.shared == nil)
        let first = SoundSynth.seotda(vanished), second = SoundSynth.seotda(refunded)
        #expect(!first.isEmpty && !second.isEmpty)
        #expect(first != second)
    }

    @Test func 공개음은_족보의_위계와_잡기를_구분한다() {
        #expect(SeotdaSounds.reveal(.evaluate(.m03Gwang, .m08Gwang)) == .gwang)
        #expect(SeotdaSounds.reveal(.evaluate(.m09Yeol, .m09Cheongdan)) == .ttaeng)
        #expect(SeotdaSounds.reveal(.evaluate(.m01Gwang, .m02Yeol)) == .named)
        #expect(SeotdaSounds.reveal(.evaluate(.m02Yeol, .m05Yeol)) == .kkeut)
        #expect(SeotdaSounds.sound(for: .showdown(hands: [:], result: .win(seat: 0, caught: .amhaengeosa)), mySeat: 0) == .catchHand)
        #expect(SeotdaSounds.sound(for: .showdown(hands: [:], result: .win(seat: 0, caught: nil)), mySeat: 0) == nil)
    }

    @Test func 합성음은_유효하고_서로_다르며_광땡이_가장_크다() {
        let waves = SeotdaSound.allCases.map { SoundSynth.seotda($0) }
        for (i, samples) in waves.enumerated() {
            #expect(!samples.isEmpty)
            #expect(samples.allSatisfy { $0.isFinite && abs($0) <= 0.86 })
            #expect((samples.map(abs).max() ?? 0) > 0.05)
            #expect(samples.count <= Int(SoundSynth.sampleRate * 0.8))
            for other in waves.dropFirst(i + 1) { #expect(samples != other) }
        }
        let peaks = [SeotdaSound.kkeut, .named, .ttaeng, .gwang].map { SoundSynth.seotda($0).map(abs).max() ?? 0 }
        #expect(peaks == peaks.sorted())
        #expect(peaks[3] > peaks[2])
    }

    @Test func 소리를_끄면_공용음과_전용음을_모두_막는다() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FeedbackSettings.soundKey)
        defer {
            if let previous { defaults.set(previous, forKey: FeedbackSettings.soundKey) }
            else { defaults.removeObject(forKey: FeedbackSettings.soundKey) }
        }
        var output: [SeotdaSound] = []
        defaults.set(false, forKey: FeedbackSettings.soundKey)
        for sound in SeotdaSound.allCases { SeotdaSounds.play(sound) { output.append($0) } }
        #expect(output.isEmpty)
        defaults.set(true, forKey: FeedbackSettings.soundKey)
        SeotdaSounds.play(.flip) { output.append($0) }
        SeotdaSounds.play(.chipsHeavy) { output.append($0) }
        #expect(output == [.flip, .chipsHeavy])
    }
}
