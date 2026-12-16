import Foundation
import GameCore
import YachtCore

extension MissionJudge {
    /// 요트: 내 점수표만 본다(져도 된다). 3–4좌석 판에서 내가 빠졌으면 아무것도 없다. 상대 단계 조건은 없다.
    static func yacht(_ state: GameState, seat: Int) -> Set<String> {
        guard state.scorecards.indices.contains(seat), !state.dropped.contains(seat) else { return [] }
        let card = state.scorecards[seat]
        var ids: Set<String> = []
        if card.entry(.smallStraight) == MissionRules.yachtSmallStraight || card.entry(.largeStraight) == MissionRules.yachtLargeStraight {
            ids.insert(MissionRules.id(GameID.yacht.rawValue, .easy))
        }
        if card.entry(.yacht) == MissionRules.yachtYacht { ids.insert(MissionRules.id(GameID.yacht.rawValue, .medium)) }
        if card.total >= MissionRules.yachtTotal { ids.insert(MissionRules.id(GameID.yacht.rawValue, .hard)) }
        return ids
    }
}

/// 판이 끝날 때 수 기록으로 한 번 판정하는 게임(오목·컵퐁·알까기·활쏘기·맞고 컴퓨터 대전).
protocol MissionGame: Game {
    static func missions(in log: MoveLog<Self>, seat: Int, rivals: [MissionRival]) -> Set<String>
}

extension Omok: MissionGame {
    static func missions(in log: MoveLog<Omok>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        MissionJudge.omok(log.state, seat: seat, rivals: rivals)
    }
}

extension CupPong: MissionGame {
    static func missions(in log: MoveLog<CupPong>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        MissionJudge.cupPong(log, seat: seat, rivals: rivals)
    }
}

extension Alkkagi: MissionGame {
    static func missions(in log: MoveLog<Alkkagi>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        MissionJudge.alkkagi(log, seat: seat, rivals: rivals)
    }
}

extension Archery: MissionGame {
    static func missions(in log: MoveLog<Archery>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        MissionJudge.archery(log.state, seat: seat)
    }
}

extension Matgo: MissionGame {
    static func missions(in log: MoveLog<Matgo>, seat: Int, rivals: [MissionRival]) -> Set<String> {
        MissionJudge.matgo(log.state, seat: seat, rivals: rivals)
    }
}

/// 판 세션과 미션 판정을 잇는다. 세는 판은 컴퓨터 대전과 온라인 대전이고, 같은 기기 대전·혼자 연습·관전은 세지 않는다.
/// 대기실에서 연 컴퓨터 판과 표가 없는 판은 `AppContainer`가 거른다.
enum MissionReport {
    /// 그 모드의 판에서 미션을 이룰 수 있는가.
    static func counts(_ mode: GameMode) -> Bool {
        switch mode {
        case .versusBot, .online: true
        case .solo, .passAndPlay: false
        }
    }

    /// 내 좌석 밖의 좌석을 상대 단계로 옮긴다. 컴퓨터는 그 단계, 다른 기기의 사람은 사람이다.
    static func rivals(_ participants: [Participant], mySeat: Int) -> [MissionRival] {
        participants.enumerated().compactMap { seat, participant in
            guard seat != mySeat else { return nil }
            switch participant {
            case .bot(let level): return MissionRival(computerLevel: level.rawValue)
            case .remote: return .person
            case .human: return nil
            }
        }
    }

    /// 서버가 끝낸 판(시간 초과·자리 비움·나감)에서 내가 진 쪽이거나 무효면 그 판의 미션을 세지 않는다. 상대가 나가 끝난 판은
    /// 그때까지 이룬 "져도 되는" 미션만 남는다(이김은 엔진 결과로만 보므로 판정 함수가 주지 않는다).
    static func serverEndCounts(_ end: ServerEnd?, mySeat: Int) -> Bool {
        guard let end else { return true }
        return end.winnerSeat == mySeat
    }

    /// 끝난 판의 수 기록으로 판정한다.
    static func board<G: MissionGame>(mode: GameMode, participants: [Participant], log: MoveLog<G>, serverEnd: ServerEnd?,
                                      spectating: Bool) -> Set<String> {
        guard counts(mode), !spectating, let seat = participants.firstIndex(where: \.isHuman),
              serverEndCounts(serverEnd, mySeat: seat) else { return [] }
        return G.missions(in: log, seat: seat, rivals: rivals(participants, mySeat: seat))
    }

    @MainActor
    static func finished<G: MissionGame>(_ match: OnlineMatch<G>) -> Set<String> {
        board(mode: match.mode, participants: match.participants, log: match.log, serverEnd: match.serverEnd,
              spectating: match.isSpectating)
    }

    /// 끝난 요트 판의 내 점수표로 판정한다.
    static func yacht(mode: GameMode, participants: [Participant], state: GameState, serverEnd: ServerEnd?) -> Set<String> {
        guard counts(mode), let seat = participants.firstIndex(where: \.isHuman), serverEndCounts(serverEnd, mySeat: seat) else { return [] }
        return MissionJudge.yacht(state, seat: seat)
    }

    /// 끝난 사과 대전의 내 기록(좌석 0)으로 판정한다. 끝나지 않은 판(나간 판)과 혼자 하는 판은 아무것도 없다.
    @MainActor
    static func apple(_ match: AppleLocalMatch) -> Set<String> {
        guard case .finished = match.phase else { return [] }
        let rivals = match.levels.compactMap { $0.flatMap { MissionRival(computerLevel: $0.rawValue) } }
        return MissionJudge.apple(bestClear: match.bestClear, scores: match.scores, seat: 0, rivals: rivals)
    }

    /// 끝난 온라인 사과 판의 내 기록으로 판정한다. 상대는 모두 사람이라 단독 1등이면 어려움도 이룬다. 무효인 판과 내가 나간 판은 아무것도 없다.
    @MainActor
    static func apple(_ match: AppleOnlineMatch) -> Set<String> {
        guard let snapshot = match.snapshot, snapshot.status == .finished, let result = match.result,
              result.reason != .void, result.reason != .iLeft else { return [] }
        let rivals = Array(repeating: MissionRival.person, count: max(snapshot.scores.count - 1, 0))
        return MissionJudge.apple(bestClear: match.bestClear, scores: snapshot.scores, seat: match.mySeat, rivals: rivals)
    }

    @MainActor
    static func finished(_ session: GameSession) -> Set<String> {
        yacht(mode: session.record.mode, participants: session.participants, state: session.visibleState, serverEnd: session.serverEnd)
    }
}
