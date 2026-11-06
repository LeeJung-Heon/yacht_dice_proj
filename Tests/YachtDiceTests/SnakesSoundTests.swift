import Foundation
import Testing
import GameCore
@testable import YachtDice

@Suite("뱀주사위 소리", .serialized)
@MainActor
struct SnakesSoundTests {
    @Test func 남아_이김은_이김·짐_소리이고_나가기는_고유한_짧은_소리다() throws {
        #expect(SnakesSounds.sounds(for: .lastStanding(seat: 0), map: .gym, mySeat: 0) == [.win])
        #expect(SnakesSounds.sounds(for: .lastStanding(seat: 2), map: .gym, mySeat: 0) == [.lose])
        let sounds = SnakesSounds.sounds(for: .left(seat: 1), map: .moon, mySeat: 0)
        #expect(sounds.count == 1)
        let sound = try #require(sounds.first)
        let samples = SoundSynth.snakes(sound)
        #expect(!samples.isEmpty && samples.contains { abs($0) > 0.01 })
        #expect(samples.allSatisfy { $0.isFinite })
        #expect(sound.milliseconds <= 500)
        for other in SnakesSound.allCases where other != sound { #expect(samples != SoundSynth.snakes(other)) }
        #expect(SnakesPlayback.duration(.left(seat: 1), map: .gym) > 0)
        #expect(SnakesPlayback.duration(.lastStanding(seat: 0), map: .gym) == 0.65)
    }

    @Test func 사건은_정한_순서와_횟수로_소리를_낸다() {
        let cases: [(Snakes.Event, [SnakesSound])] = [
            (.rolled(seat: 0, dice: .init(2, 4)), [.rollA, .land]),
            (.walked(seat: 0, path: [2, 3, 4]), [.gymStep, .gymStep, .gymStep]),
            (.climbed(seat: 0, from: 6, to: 27), [.gymUp]),
            (.descended(seat: 0, from: 30, to: 9), [.gymDown]),
            (.bounced(seat: 0), [.bounce]), (.iceSlid(seat: 0, path: [28, 29]), [.iceSlide]),
            (.conveyed(seat: 0, path: [33, 34]), [.conveyor]),
            (.cratered(seat: 0, from: 33, to: 32), [.gravity]),
            (.wave(pushes: [.init(seat: 0, from: 24, to: 23), .init(seat: 1, from: 39, to: 38)]), [.wave]),
            (.stacked(cell: 5, seats: [0, 1, 2, 3]), [.stack]), (.double(seat: 0), [.double]),
            (.won(seat: 0), [.win]), (.won(seat: 1), [.lose]),
            (.roundEnded(round: 3), []), (.turn(seat: 1), [])
        ]
        for (event, expected) in cases {
            #expect(SnakesSounds.sounds(for: event, map: .gym, mySeat: 0) == expected)
        }
    }

    @Test func 다섯_맵의_세_소리는_서로_다르다() {
        for event in [Snakes.Event.walked(seat: 0, path: [2]), .climbed(seat: 0, from: 6, to: 27), .descended(seat: 0, from: 30, to: 9)] {
            let keys = Snakes.MapID.allCases.flatMap { SnakesSounds.sounds(for: event, map: $0, mySeat: 0) }
            #expect(Set(keys).count == 5)
        }
    }

    @Test func 스물여섯_표본의_길이와_피크는_시안과_같고_서로_다르다() {
        let common: [(SnakesSound, Int, Float)] = [
            (.rollA, 860, 0.535), (.land, 110, 0.44), (.stack, 180, 0.36), (.win, 650, 0.52),
            (.lose, 340, 0.39), (.double, 370, 0.48), (.bounce, 270, 0.43), (.iceSlide, 750, 0.43),
            (.wave, 1200, 0.48), (.conveyor, 560, 0.40), (.gravity, 650, 0.42)
        ]
        let mapCases: [(SnakesSound, Int, Float)] = [
            (.gymStep, 95, 0.32), (.gymUp, 1080, 0.46), (.gymDown, 1250, 0.46),
            (.iceStep, 105, 0.32), (.iceUp, 1120, 0.46), (.iceDown, 1320, 0.46),
            (.poolStep, 130, 0.32), (.poolUp, 1050, 0.46), (.poolDown, 1380, 0.46),
            (.workshopStep, 100, 0.32), (.workshopUp, 1250, 0.46), (.workshopDown, 1100, 0.46),
            (.moonStep, 110, 0.32), (.moonUp, 1400, 0.46), (.moonDown, 1500, 0.46)
        ]
        #expect(Set(common.map(\.0) + mapCases.map(\.0)).count == 26)
        var waves: [[Float]] = []
        for (sound, ms, peak) in common + mapCases {
            let wave = SoundSynth.snakes(sound)
            #expect(wave.count == Int(ceil(Double(ms) / 1000 * 44_100)))
            #expect(wave.allSatisfy { $0.isFinite })
            #expect(abs((wave.map(abs).max() ?? 0) - peak) < 0.001)
            #expect(!waves.contains(wave))
            #expect(SoundSynth.snakes(sound) == wave)
            waves.append(wave)
        }
    }

    @Test func 소리_끄기는_모든_소리를_막는다() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FeedbackSettings.soundKey)
        defer {
            if let previous { defaults.set(previous, forKey: FeedbackSettings.soundKey) }
            else { defaults.removeObject(forKey: FeedbackSettings.soundKey) }
        }
        var output: [SnakesSound] = []
        defaults.set(false, forKey: FeedbackSettings.soundKey)
        for sound in SnakesSound.allCases { SnakesSounds.play(sound) { output.append($0) } }
        #expect(output.isEmpty)
        defaults.set(true, forKey: FeedbackSettings.soundKey)
        SnakesSounds.play(.rollA) { output.append($0) }
        #expect(output == [.rollA])
    }
}
