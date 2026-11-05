/// 맞고와 섯다에서 함께 쓸 화투 효과음을 구분한다.
enum HwatuSound: String, CaseIterable, Sendable {
    case slap, bomb, flip, capture, ppeok, jjok, ttadak, sweep, steal, shake
    case go, stop, win, lose, draw, chongtong
}

@MainActor
enum HwatuSounds {
    static func play(_ sound: HwatuSound, output: (HwatuSound) -> Void = {
        SoundPlayer.shared.play(SoundSynth.hwatu($0), key: "hwatu.\($0.rawValue)")
    }) {
        guard FeedbackSettings.soundEnabled else { return }
        output(sound)
    }
}
