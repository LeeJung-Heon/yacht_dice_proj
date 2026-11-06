import GameCore

enum SeotdaSound: String, CaseIterable, Sendable {
    case deal, flip, chipsLight, chipsMedium, chipsHeavy, fold, tension
    case kkeut, named, ttaeng, gwang, catchHand, sweep, rematch, win, lose

    var shared: HwatuSound? {
        switch self { case .flip: .flip; case .win: .win; case .lose: .lose; default: nil }
    }
}

/// 엔진 사건과 공개 단계를 소리로 옮긴다. 화면과 합성기는 서로의 구현을 알지 않는다.
@MainActor
enum SeotdaSounds {
    static func sound(for event: Seotda.Event, mySeat: Int) -> SeotdaSound? {
        switch event {
        case .ante(_, let amount): chips(amount)
        case .dealt: .deal
        case .bet(_, let move, let amount): move == .die ? .fold : amount > 0 ? chips(amount) : nil
        case .secondRound: .tension
        case .showdown(_, let result):
            if case .win(_, let caught) = result, caught != nil { .catchHand } else { nil }
        case .uncontested: nil
        case .rematch: .rematch
        case .won: .sweep
        // 일어난 사람은 다시 앉지 못하므로 내가 일어나는 순간이 내 경기의 끝이다. 진 소리는 거기서 한 번 낸다.
        case .stoodUp(let seat): seat == mySeat ? .lose : .fold
        case .matchOver(let winner): winner == mySeat ? .win : nil
        // 20b 사건의 소리와 움직임은 Codex 화면 작업(CODEX-seotda-online.md)에서 정한다.
        case .reveal, .vanished, .refunded: nil
        }
    }

    static func reveal(_ hand: SeotdaHand) -> SeotdaSound {
        switch hand.step { case 1...2: .gwang; case 3...12: .ttaeng; case 13...18: .named; default: .kkeut }
    }

    private static func chips(_ amount: Int) -> SeotdaSound {
        amount >= 100_000 ? .chipsHeavy : amount >= 30_000 ? .chipsMedium : .chipsLight
    }

    static func play(_ sound: SeotdaSound, output: (SeotdaSound) -> Void = { sound in
        if let shared = sound.shared { HwatuSounds.play(shared) }
        else { SoundPlayer.shared.play(SoundSynth.seotda(sound), key: "seotda.\(sound.rawValue)") }
    }) {
        guard FeedbackSettings.soundEnabled else { return }
        output(sound)
    }
}
