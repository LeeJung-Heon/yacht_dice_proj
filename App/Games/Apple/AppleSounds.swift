/// 한 판의 사건을 재생할 소리 순서로 바꾼다. 지운 개수는 내 수가 성공했을 때만 받는다.
struct AppleSounds {
    enum Ending {
        case timeUp, noMoves
        /// 온라인 판에서 다른 사람이 모두 나가 끝났다. 끝 소리 없이 이김 소리만 낸다.
        case othersLeft
    }

    enum Event {
        case started
        case cleared(Int)
        case remaining(Int)
        case finished(Ending, myRank: Int?, hasOpponents: Bool)
        case left
    }

    private enum Phase { case ready, playing, stopped }
    private var phase: Phase = .ready
    private var lastTick = 11

    mutating func cues(for event: Event) -> [AppleSound] {
        guard phase != .stopped else { return [] }
        switch event {
        case .started:
            guard phase == .ready else { return [] }
            phase = .playing
            return [.start]
        case .cleared(let count):
            guard phase == .playing, count >= 2 else { return [] }
            return [count == 2 ? .clear2 : count <= 4 ? .clear34 : .clear5]
        case .remaining(let seconds):
            guard phase == .playing, seconds > 0, seconds < lastTick else { return [] }
            lastTick = seconds
            return [seconds <= 3 ? .tick3 : .tick]
        case .finished(let reason, let myRank, let hasOpponents):
            // 처음부터 둘 수 없는 판은 화면이 열릴 때 이미 끝나 있다.
            var result: [AppleSound] = phase == .ready ? [.start] : []
            phase = .stopped
            switch reason {
            case .timeUp: result.append(.timeUp)
            case .noMoves: result.append(.noMoves)
            case .othersLeft: break
            }
            if hasOpponents, let myRank { result.append(myRank == 1 ? .win : .lose) }
            return result
        case .left:
            phase = .stopped
            return []
        }
    }

    @MainActor
    mutating func play(_ event: Event) {
        for sound in cues(for: event) { Self.play(sound) }
    }

    @MainActor
    static func play(_ sound: AppleSound, output: (AppleSound) -> Void = {
        SoundPlayer.shared.play(SoundSynth.apple($0), key: "apple.\($0.rawValue)")
    }) {
        guard FeedbackSettings.soundEnabled else { return }
        output(sound)
    }
}
