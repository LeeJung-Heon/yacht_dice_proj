import Foundation
import Testing
@testable import YachtDice

@Suite("사과 게임 소리")
struct AppleSoundTests {
    @Test("시안의 길이와 최대 진폭을 지키고 소리마다 서로 다른 파형을 재현한다")
    func 표본() throws {
        let expected: [(AppleSound, Int, Float)] = [
            (.clear2, 100, 0.42), (.clear34, 120, 0.45), (.clear5, 140, 0.48),
            (.tick, 40, 0.31), (.tick3, 40, 0.34), (.start, 340, 0.46),
            (.timeUp, 540, 0.47), (.noMoves, 430, 0.44), (.win, 800, 0.52), (.lose, 460, 0.40)
        ]
        #expect(Set(expected.map(\.0)) == Set(AppleSound.allCases))
        var waves: [[Float]] = []
        for (sound, ms, peak) in expected {
            let wave = SoundSynth.apple(sound)
            try #require(!wave.isEmpty, "\(sound)")
            #expect(wave.count == ms * 44_100 / 1_000, "\(sound)")
            #expect(wave.allSatisfy { $0.isFinite }, "\(sound)")
            #expect(wave.map(abs).max() == peak, "\(sound)")
            #expect(!waves.contains(wave), "\(sound)")
            #expect(SoundSynth.apple(sound) == wave, "\(sound)")
            waves.append(wave)
        }
    }

    @Test("시작음은 판마다 한 번만 나고 내가 지운 개수에 따라 소리가 달라진다")
    func 지우기() {
        var sounds = AppleSounds()
        #expect(sounds.cues(for: .started) == [.start])
        #expect(sounds.cues(for: .started).isEmpty)
        let cases: [(Int, [AppleSound])] = [
            (0, []), (1, []), (2, [.clear2]), (3, [.clear34]), (4, [.clear34]), (5, [.clear5]), (6, [.clear5])
        ]
        for (count, expected) in cases {
            #expect(sounds.cues(for: .cleared(count)) == expected)
        }
    }

    @Test("마지막 10초에 매초 한 번만 울리고 3초부터 음이 높아진다")
    func 초침() {
        var sounds = AppleSounds()
        _ = sounds.cues(for: .started)
        let cases: [(Int, [AppleSound])] = [
            (11, []), (10, [.tick]), (9, [.tick]), (8, [.tick]), (7, [.tick]), (6, [.tick]), (5, [.tick]),
            (4, [.tick]), (3, [.tick3]), (2, [.tick3]), (1, [.tick3]), (0, [])
        ]
        for (seconds, expected) in cases {
            #expect(sounds.cues(for: .remaining(seconds)) == expected)
            #expect(sounds.cues(for: .remaining(seconds)).isEmpty)
        }
    }

    @MainActor
    @Test("혼자 하면 끝 소리만 나고 대전에서는 단독·공동 1등과 2등에 맞춰 결과음이 이어진다")
    func 끝() {
        let cases: [(AppleSounds.Ending, [Int], [AppleSound])] = [
            (.timeUp, [8], [.timeUp]), (.noMoves, [8], [.noMoves]),
            (.timeUp, [8, 6], [.timeUp, .win]), (.noMoves, [8, 8], [.noMoves, .win]),
            (.timeUp, [6, 8], [.timeUp, .lose]), (.noMoves, [6, 8, 4], [.noMoves, .lose])
        ]
        for (reason, scores, expected) in cases {
            var sounds = AppleSounds()
            _ = sounds.cues(for: .started)
            let end = AppleSounds.Event.finished(reason, myRank: AppleLocalMatch.ranks(scores)[0], hasOpponents: scores.count > 1)
            #expect(sounds.cues(for: end) == expected)
            #expect(sounds.cues(for: end).isEmpty)
            #expect(sounds.cues(for: .remaining(1)).isEmpty)
        }
    }

    @Test("처음부터 지울 수 없는 판도 시작음 뒤에 종료음이 난다")
    func 바로_끝() {
        var sounds = AppleSounds()
        #expect(sounds.cues(for: .finished(.noMoves, myRank: 1, hasOpponents: false)) == [.start, .noMoves])
    }

    @Test("온라인 판에서 다른 사람이 모두 나가 끝나면 끝 소리 없이 이김 소리만 난다")
    func 상대가_모두_나감() {
        var sounds = AppleSounds()
        #expect(sounds.cues(for: .started) == [.start])
        #expect(sounds.cues(for: .finished(.othersLeft, myRank: 1, hasOpponents: true)) == [.win])
        #expect(sounds.cues(for: .remaining(3)).isEmpty)
    }

    @Test("나간 판에서는 뒤늦게 초침과 종료가 와도 소리가 나지 않는다")
    func 나가기() {
        var sounds = AppleSounds()
        #expect(sounds.cues(for: .started) == [.start])
        #expect(sounds.cues(for: .remaining(4)) == [.tick])
        #expect(sounds.cues(for: .left).isEmpty)
        #expect(sounds.cues(for: .remaining(3)).isEmpty)
        #expect(sounds.cues(for: .finished(.timeUp, myRank: 1, hasOpponents: true)).isEmpty)
    }

    /// 화면은 서버가 나가기를 받아들인 뒤에만 `.left`를 보낸다. 실패해 판이 이어지면 소리도 이어진다.
    @Test("나가기가 실패해 나가기 사건을 보내지 않은 판은 초침과 결과음이 그대로 난다")
    func 나가기_실패() {
        var sounds = AppleSounds()
        #expect(sounds.cues(for: .started) == [.start])
        #expect(sounds.cues(for: .remaining(4)) == [.tick])
        #expect(sounds.cues(for: .remaining(3)) == [.tick3])
        #expect(sounds.cues(for: .finished(.timeUp, myRank: 1, hasOpponents: true)) == [.timeUp, .win])
    }

    @MainActor
    @Test("소리 설정을 끄면 어떤 소리도 재생하지 않는다")
    func 소리_설정() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: FeedbackSettings.soundKey)
        defer { defaults.set(previous, forKey: FeedbackSettings.soundKey) }
        var output: [AppleSound] = []
        defaults.set(false, forKey: FeedbackSettings.soundKey)
        for sound in AppleSound.allCases { AppleSounds.play(sound) { output.append($0) } }
        #expect(output.isEmpty)
        defaults.set(true, forKey: FeedbackSettings.soundKey)
        AppleSounds.play(.tick) { output.append($0) }
        #expect(output == [.tick])
    }
}
