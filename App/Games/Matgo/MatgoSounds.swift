/// 맞고의 공개 사건을 공용 화투 소리로 옮긴다. 화면과 규칙 엔진은 소리를 고르지 않는다.
@MainActor
enum MatgoSounds {
    static func sound(for event: MatgoTableModel.Event) -> HwatuSound? {
        switch event {
        case .played(_, let cards): cards.isEmpty ? nil : cards.count >= 3 ? .bomb : .slap
        case .flipped: .flip
        case .captured(_, let cards): cards.isEmpty ? nil : .capture
        case .ppeok: .ppeok
        case .jjok: .jjok
        case .ttadak: .ttadak
        case .sseul: .sweep
        case .stolePi: .steal
        case .shake: .shake
        // 폭탄의 충격은 앞선 석 장 착지에서 냈으므로 배지에서는 반복하지 않는다.
        case .bomb: nil
        case .go: .go
        case .nagari: .draw
        }
    }

    static func ending(_ result: MatgoTableModel.Result, mySeat: Int) -> [HwatuSound] {
        // 나가리는 재생기가 보완하는 사건에서 한 번만 알린다.
        guard let winner = result.winner else { return [] }
        // 별도 스톱 사건이 없어 일반 승패 확정에 종료음을 붙인다. 총통은 전용 신호로 바꾼다.
        return [result.isChongtong ? .chongtong : .stop, winner == mySeat ? .win : .lose]
    }

    static func play(_ event: MatgoTableModel.Event) {
        if let sound = sound(for: event) { HwatuSounds.play(sound) }
    }

    static func play(_ result: MatgoTableModel.Result, mySeat: Int) {
        for sound in ending(result, mySeat: mySeat) { HwatuSounds.play(sound) }
    }
}
