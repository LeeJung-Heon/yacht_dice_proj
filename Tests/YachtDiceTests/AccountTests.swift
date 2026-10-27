import CryptoKit
import Foundation
import Supabase
import Testing
@testable import YachtDice

@Suite("계정")
struct AccountTests {
    @Test func 논스는_원문의_SHA256이고_매번_다르다() {
        let first = AppleNonce.make(), second = AppleNonce.make()
        let digest = SHA256.hash(data: Data(first.raw.utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(first.hashed == digest)
        #expect(first.raw.count == 64 && first.raw != second.raw)
    }

    @Test func 표시_이름은_닉네임과_네_자리_번호다() throws {
        let json = #"{"uid":"11111111-1111-4111-8111-111111111111","nickname":"주사위","tag":42,"avatar_style":3}"#
        let account = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
        #expect(account.displayName == "주사위#0042" && account.avatarStyle == 3)
        let unnamed = Account(uid: account.uid, nickname: nil, tag: nil, avatarStyle: 0)
        #expect(unnamed.displayName == nil)
    }

    @Test func 서버_오류는_한국어_계정_오류가_된다() {
        let cases: [(String, SupabaseService.ServiceError, String)] = [
            ("account required", .accountRequired, "로그인해야 온라인 대전을 할 수 있다"),
            ("nickname required", .nicknameRequired, "닉네임을 먼저 정해 주세요"),
            ("invalid nickname", .invalidNickname, "닉네임은 한글·영문·숫자 2–10자다"),
            ("banned nickname", .bannedNickname, "쓸 수 없는 닉네임이다"),
            ("nickname cooldown", .nicknameCooldown, "닉네임은 하루에 한 번 바꿀 수 있다"),
            ("nickname taken", .nicknameTaken, "이 닉네임은 지금 번호로 쓸 수 없다"),
            ("nickname full", .nicknameFull, "이 닉네임은 더 만들 수 없다"),
        ]
        for (message, expected, text) in cases {
            let mapped = SupabaseService.mappedError(PostgrestError(code: "P0001", message: message))
            #expect((mapped as? SupabaseService.ServiceError) == expected, "\(message)")
            #expect(expected.errorDescription == text)
        }
    }

    @Test func 전적은_계정이면_계정_전적을_익명이면_예전_키를_읽는다() {
        let uid = UUID(uuidString: "AAAAAAAA-1111-4111-8111-111111111111")!
        #expect(RecordsStore.recordSource(uid: uid, isAccount: true, playerID: "G:1") == .account(uid))
        #expect(RecordsStore.recordSource(uid: uid, isAccount: false, playerID: "G:1")
                == .legacy(["G:1", uid.uuidString.lowercased()]))
        #expect(RecordsStore.recordSource(uid: nil, isAccount: false, playerID: nil) == .none)
    }

    @Test func 계정_전적_줄은_내_키로_묶인다() throws {
        let json = #"[{"uid":"aaaaaaaa-1111-4111-8111-111111111111","game":"omok","wins":2,"losses":1,"draws":0}]"#
        let rows = try JSONDecoder().decode([AccountRecordRow].self, from: Data(json.utf8))
        #expect(rows.map(\.recordRow) == [RecordRow(player: "aaaaaaaa-1111-4111-8111-111111111111", game: "omok", wins: 2, losses: 1, draws: 0)])
    }
}
