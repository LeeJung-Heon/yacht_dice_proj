import Foundation
import GameCore
import Observation
import Supabase
import YachtCore

/// Supabase 클라이언트 하나와 익명 로그인, 방 만들기·들어가기·내 매치 목록.
/// GameKit이 `GameCenterService`에 갇혀 있듯 Supabase SDK는 여기와 `SupabaseTurnTransport`에만 있다.
@MainActor
@Observable
final class SupabaseService {
    enum AuthState: Equatable {
        case unknown
        case signedIn(uid: UUID)
        /// 세션이 없다. 새 앱은 익명 세션을 새로 만들지 않으므로 로그인하기 전의 기본 상태다.
        case signedOut
        case unavailable(String)
    }

    let client: SupabaseClient
    private(set) var authState: AuthState = .unknown
    private(set) var myMatches: [MatchRow] = []
    /// `link_profile`로 이 uid에 이어 둔 gamePlayerID. 서버는 이어지지 않은 플레이어를 좌석에 적는 것을
    /// 거부하므로, 방을 만들거나 들어갈 때 보내는 값은 로그인 여부가 아니라 이 값으로 가른다.
    private(set) var linkedPlayer: String?
    /// 지금 세션이 예전 앱이 만든 익명 세션인지. 익명 세션은 온라인 대전에 쓰지 않고 기록 옮기기에만 쓴다.
    private(set) var isAnonymousSession = false
    /// 로그인한 계정의 프로필. 익명이거나 로그아웃이면 nil.
    private(set) var account: Account?
    /// 신고를 처리하는 관리자 계정인지. 서버 `app_admins`가 정한다.
    private(set) var isAdmin = false
    /// 옮기기를 끝낼 때까지 남겨 두는 표와 익명 세션의 refresh token. 키체인에 둔다.
    private let transferStore: AuthLocalStorage
    /// 표가 무효가 됐을 때 남긴 익명 세션으로 새 표를 받는 별도 클라이언트.
    private let sideClient: () -> SupabaseClient
    private static let pendingTransferKey = "account.pendingTransfer"

    /// 끝내지 못한 기록 옮기기가 있는지. 다음 복원에서 이어서 낸다.
    var transferPending: Bool { loadPendingTransfer() != nil }

    init(client: SupabaseClient = SupabaseClient(supabaseURL: SupabaseConfig.url,
                                                 supabaseKey: SupabaseConfig.publishableKey),
         sideClient: (() -> SupabaseClient)? = nil,
         transferStore: AuthLocalStorage = KeychainLocalStorage(service: "yacht.account.transfer")) {
        self.client = client
        self.transferStore = transferStore
        self.sideClient = sideClient ?? {
            SupabaseClient(supabaseURL: SupabaseConfig.url, supabaseKey: SupabaseConfig.publishableKey,
                           options: .init(auth: .init(storage: EphemeralAuthStorage(), autoRefreshToken: false)))
        }
    }

    var uid: UUID? {
        if case .signedIn(let uid) = authState { return uid }
        return nil
    }

    /// Sign in with Apple로 로그인한 계정 세션인지.
    var isAccount: Bool { uid != nil && !isAnonymousSession }

    /// 익명 로그인. 이미 세션이 있으면 그것을 쓴다. 새 앱 화면은 부르지 않고, 익명 길을 시험하는 E2E가 쓴다.
    func signIn() async {
        do {
            if let session = try? await client.auth.session {
                adopt(session.user)
            } else {
                let session = try await client.auth.signInAnonymously()
                adopt(session.user)
            }
            await reloadMatches()
        } catch {
            authState = .unavailable("로그인 실패: \(error.localizedDescription)")
        }
    }

    /// 저장된 세션을 되살린다. 세션이 없으면 익명 세션을 만들지 않고 `.signedOut`으로 둔다.
    func restoreSession() async {
        guard let session = try? await client.auth.session else {
            authState = .signedOut; isAnonymousSession = false; account = nil
            return
        }
        adopt(session.user)
        if isAccount {
            account = try? await client.rpc("ensure_account").execute().value
            isAdmin = (try? await client.rpc("am_i_admin").execute().value) ?? false
            _ = await finishPendingTransfer()
        }
        await reloadMatches()
    }

    /// Apple이 준 ID 토큰으로 로그인한다. 이 기기에 익명 세션이 있으면 그 기록을 새 계정으로 옮기고 옮긴 수를 돌려준다.
    /// 표와 익명 세션의 refresh token을 먼저 남겨 둔다. 로그인하면 이 기기의 익명 세션이 사라지므로, 표를 받지 못하면 로그인하지 않는다.
    func signInWithApple(idToken: String, rawNonce: String) async throws -> TransferSummary? {
        if isAnonymousSession, uid != nil {
            do {
                let anonymous = try await client.auth.session
                let ticket: UUID = try await client.rpc("begin_account_transfer").execute().value
                savePendingTransfer(PendingTransfer(ticket: ticket, refreshToken: anonymous.refreshToken))
            } catch {
                throw ServiceError.transferUnavailable
            }
        }
        do {
            let session = try await client.auth.signInWithIdToken(
                credentials: .init(provider: .apple, idToken: idToken, nonce: rawNonce))
            adopt(session.user)
            account = try await client.rpc("ensure_account").execute().value
            isAdmin = (try? await client.rpc("am_i_admin").execute().value) ?? false
        } catch { throw Self.mappedError(error) }
        let summary = await finishPendingTransfer()
        await reloadMatches()
        return summary
    }

    /// 남겨 둔 표로 익명 기록을 옮긴다. 표가 무효(10분이 지났거나 이미 씀)면 남긴 익명 세션으로 새 표를 받아 한 번 더 내고,
    /// 망 오류면 표를 남겨 다음 복원에서 다시 낸다. 익명 세션까지 되살릴 수 없을 때만 포기한다.
    private func finishPendingTransfer() async -> TransferSummary? {
        guard isAccount, let pending = loadPendingTransfer() else { return nil }
        do {
            let summary = try await completeTransfer(pending.ticket)
            clearPendingTransfer()
            return summary
        } catch let error as PostgrestError where error.message == "transfer invalid" {
            do {
                let side = sideClient()
                let anonymous = try await side.auth.refreshSession(refreshToken: pending.refreshToken)
                let ticket: UUID = try await side.rpc("begin_account_transfer").execute().value
                savePendingTransfer(PendingTransfer(ticket: ticket, refreshToken: anonymous.refreshToken))
                let summary = try await completeTransfer(ticket)
                clearPendingTransfer()
                return summary
            } catch is URLError {
                return nil
            } catch {
                // 익명 세션이 더는 살아 있지 않거나 익명이 아니다. 옮길 기록이 없다.
                clearPendingTransfer()
                return nil
            }
        } catch {
            return nil
        }
    }

    private func completeTransfer(_ ticket: UUID) async throws -> TransferSummary {
        try await client.rpc("complete_account_transfer", params: ["p_token": ticket]).execute().value
    }

    private struct PendingTransfer: Codable {
        let ticket: UUID
        let refreshToken: String
    }
    private func loadPendingTransfer() -> PendingTransfer? {
        (try? transferStore.retrieve(key: Self.pendingTransferKey)).flatMap { $0 }.flatMap { try? JSONDecoder().decode(PendingTransfer.self, from: $0) }
    }
    private func savePendingTransfer(_ pending: PendingTransfer) {
        if let data = try? JSONEncoder().encode(pending) { try? transferStore.store(key: Self.pendingTransferKey, value: data) }
    }
    private func clearPendingTransfer() {
        try? transferStore.remove(key: Self.pendingTransferKey)
    }

    /// 이 기기의 푸시 토큰을 지금 계정에 올린다. 다른 계정이 쓰던 토큰이면 서버가 주인을 바꾼다.
    func registerDeviceToken(_ token: String) async throws {
        try await client.rpc("register_device_token", params: Self.deviceTokenParameters(token: token)).execute()
    }

    struct DeviceTokenParameters: Encodable {
        let p_token: String
        let p_platform: String
        /// 이 앱이 아는 게임. 서버는 이 목록에 없는 게임의 초대 푸시를 이 기기에 보내지 않는다.
        let p_games: [String]
    }

    static func deviceTokenParameters(token: String) -> DeviceTokenParameters {
        DeviceTokenParameters(p_token: token, p_platform: "ios", p_games: rulesVersions.keys.sorted())
    }

    /// 닉네임을 정하거나 바꾼다. 번호는 서버가 처음 한 번 정한다.
    func setNickname(_ nickname: String) async throws {
        do {
            account = try await client.rpc("set_nickname", params: ["p_nickname": nickname]).execute().value
        } catch { throw Self.mappedError(error) }
    }

    /// 로그아웃 전에 이 기기의 푸시 토큰을 지워, 로그아웃한 기기에 예전 계정의 차례 알림이 가지 않게 한다.
    func signOut(releasingDeviceToken token: String? = nil) async {
        if let token {
            _ = try? await client.from("device_tokens").delete().eq("token", value: token).execute()
        }
        try? await client.auth.signOut()
        clearSession()
    }

    /// 앱 안 계정 삭제. Apple 재로그인의 인증 코드를 delete-account 함수에 보내고, 지워지면 이 기기의 세션도 비운다.
    func deleteAccount(authorizationCode: String) async throws {
        struct Body: Encodable { let authorizationCode: String }
        struct Result: Decodable { let deleted: Bool }
        do {
            let token = try await client.auth.session.accessToken
            let result: Result = try await client.functions.invoke(
                "delete-account",
                options: .init(headers: ["Authorization": "Bearer \(token)"], body: Body(authorizationCode: authorizationCode)))
            guard result.deleted else { throw ServiceError.deleteFailed }
        } catch let error as ServiceError { throw error }
        catch { throw ServiceError.deleteFailed }
        // 서버의 사용자는 이미 없으므로 이 기기의 세션만 지운다.
        try? await client.auth.signOut(scope: .local)
        clearSession()
    }

    private func clearSession() {
        authState = .signedOut; isAnonymousSession = false; account = nil; linkedPlayer = nil; myMatches = []; isAdmin = false
    }

    private func adopt(_ user: User) {
        authState = .signedIn(uid: user.id)
        isAnonymousSession = user.isAnonymous
        if user.isAnonymous { account = nil }
    }

    /// 방을 만든다. 호스트는 대기 방을 하나만 가지므로 먼저 이전 대기 방을 지우고, 코드가 겹치면 다시 뽑는다.
    /// `log`는 게임별 빈 로그다 — 요트는 `MatchLog`, 그 외는 게임이 정하는 모양의 JSON.
    func createRoom(name: String, game: String = "yacht", player: String? = nil, stake: Int? = nil) async throws -> MatchRow {
        guard let uid else { throw ServiceError.notSignedIn }
        if myMatches.contains(where: { $0.status == "playing" && $0.clock != nil && ($0.hostUid == uid || $0.guestUid == uid) }) {
            throw ServiceError.matchInProgress
        }
        let log = try Self.initialLog(for: game)
        do {
            try await client.from("matches").delete()
                .eq("host_uid", value: uid.uuidString).eq("status", value: "waiting").execute()
            var generator = SystemRandomNumberGenerator()
            for attempt in 0..<5 {
                let insert = NewMatch(code: MatchRow.makeCode(using: &generator), hostUid: uid, hostName: name,
                                      log: log, game: game, hostPlayer: player, stake: stake)
                do {
                    return try await client.from("matches").insert(insert).select().single().execute().value
                } catch let error as PostgrestError where error.code == "23505" && attempt < 4 {
                    continue
                }
            }
            throw ServiceError.codeCollision
        } catch { throw Self.mappedError(error) }
    }

    func joinRoom(code: String, name: String, game: String = "yacht", player: String? = nil, stake: Int? = nil) async throws -> MatchRow {
        guard uid != nil else { throw ServiceError.notSignedIn }
        let params = try JoinRoomParameters(code: code, name: name, game: game, player: player, stake: stake)
        do {
            return try await client.rpc("join_match", params: params).single().execute().value
        } catch { throw Self.mappedError(error) }
    }

    nonisolated static func mappedError(_ error: any Error) -> any Error {
        guard let error = error as? PostgrestError else { return error }
        switch error.message {
        case "account required": return ServiceError.accountRequired
        case "nickname required": return ServiceError.nicknameRequired
        case "invalid nickname": return ServiceError.invalidNickname
        case "banned nickname": return ServiceError.bannedNickname
        case "nickname cooldown": return ServiceError.nicknameCooldown
        case "nickname taken": return ServiceError.nicknameTaken
        case "nickname full": return ServiceError.nicknameFull
        case "invalid photo": return ServiceError.invalidPhoto
        case "moderation hold": return ServiceError.moderationHold
        case "account suspended": return ServiceError.accountSuspended
        case "insufficient funds": return ServiceError.insufficientFunds
        case "stake changed": return ServiceError.stakeChanged
        case "room full": return ServiceError.roomFull
        case "wrong password": return ServiceError.wrongPassword
        case "not ready": return ServiceError.notReady
        case "not host": return ServiceError.notHost
        case "room not found": return ServiceError.roomNotFound
        case "account not found": return ServiceError.accountNotFound
        case "invalid title": return ServiceError.invalidTitle
        case "invalid password": return ServiceError.invalidPassword
        case "room is playing": return ServiceError.roomPlaying
        case "invalid stake", "invalid capacity", "invalid game", "invalid level": return ServiceError.invalidRoomSetting
        case "match in progress": return ServiceError.matchInProgress
        case "match cannot be deleted": return ServiceError.cannotDelete
        case "rules version mismatch": return ServiceError.rulesVersionMismatch
        case "game mismatch": return ServiceError.gameMismatch
        case "log seats mismatch": return ServiceError.logSeatsMismatch
        default: return error
        }
    }

    /// 새 판의 첫 로그. 요트는 앉을 인원(대기실의 방 인원)만큼의 좌석으로 연다 — 서버는 3–4좌석 방에서 인원이 다르면
    /// `log seats mismatch`로 거절하고, 앱도 인원이 다른 로그로는 판을 열지 않는다. 다른 게임은 늘 2인이다.
    static func initialLog(for game: String, playerCount: Int = 2) throws -> JSONValue {
        let data: Data
        switch game {
        case "yacht": data = try MatchLog.awaitingOpening(playerCount: playerCount).encoded()
        case Omok.id: data = try MoveLog<Omok>.awaitingOpening().encoded()
        case CupPong.id: data = try MoveLog<CupPong>.awaitingOpening().encoded()
        case Alkkagi.id: data = try MoveLog<Alkkagi>.awaitingOpening().encoded()
        case Archery.id: data = try MoveLog<Archery>.awaitingOpening().encoded()
        // 사람끼리 맞고는 서버가 로그를 정한다(p_log를 쓰지 않는다). 컴퓨터가 앉은 방의 기기 판도 이 로그로 시작한다.
        case Matgo.id: data = try MoveLog<Matgo>.awaitingOpening().encoded()
        // 섯다 방은 서버가 로그를 정한다(p_log를 쓰지 않는다).
        case Seotda.id: data = try JSONEncoder().encode(["rulesVersion": Seotda.rulesVersion])
        // 뱀주사위 방도 서버가 로그(맵·판)를 정한다.
        case Snakes.id: data = try JSONEncoder().encode(["rulesVersion": Snakes.rulesVersion])
        // 사과 게임 방은 서버가 판을 만든다(서버는 이 로그를 쓰지 않는다).
        case AppleGame.id: data = try JSONEncoder().encode(["rulesVersion": AppleGame.rulesVersion])
        default: throw ServiceError.unsupportedGame
        }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    /// 이 앱의 게임별 규칙 버전. 대기실에 앉을 때 서버에 알리면 서버가 토너먼트 시작 때 사람 좌석의 버전과 방장의 첫 로그를
    /// 견준다(대진 판은 방장 앱의 첫 로그로 열리므로 버전이 다르면 다른 사람 앱이 판을 열지 못한다).
    static var rulesVersions: [String: Int] {
        ["yacht": MatchLog.rulesVersion, Omok.id: Omok.rulesVersion, CupPong.id: CupPong.rulesVersion,
         Alkkagi.id: Alkkagi.rulesVersion, Archery.id: Archery.rulesVersion, Matgo.id: Matgo.rulesVersion, Seotda.id: Seotda.rulesVersion,
         Snakes.id: Snakes.rulesVersion, AppleGame.id: AppleGame.rulesVersion]
    }

    struct JoinRoomParameters: Encodable {
        let code: String
        let name: String
        let game: String
        let player: String?
        let rulesVersion: Int
        /// 판돈을 아는 앱이라는 표시. 이것이 없는 예전 앱은 판돈 방에 들어가지 못한다.
        let stakes = true
        /// 참가 확인 카드에서 본 판돈. 방장이 그 사이 판돈을 바꾸면 서버가 거절한다. 판돈 없는 방은 null이다.
        let stake: Int?

        init(code: String, name: String, game: String, player: String?, stake: Int? = nil) throws {
            self.code = code; self.name = name; self.game = game; self.player = player; self.stake = stake
            switch game {
            case "yacht": rulesVersion = MatchLog.rulesVersion
            case Omok.id: rulesVersion = Omok.rulesVersion
            case CupPong.id: rulesVersion = CupPong.rulesVersion
            case Alkkagi.id: rulesVersion = Alkkagi.rulesVersion
            case Archery.id: rulesVersion = Archery.rulesVersion
            default: throw ServiceError.unsupportedGame
            }
        }

        enum CodingKeys: String, CodingKey {
            case code = "p_code", name = "p_name", game = "p_game", player = "p_player"
            case rulesVersion = "p_rules_version", stakes = "p_stakes", stake = "p_stake"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(code, forKey: .code)
            try container.encode(name, forKey: .name)
            try container.encode(game, forKey: .game)
            try container.encodeIfPresent(player, forKey: .player)
            try container.encode(rulesVersion, forKey: .rulesVersion)
            try container.encode(stakes, forKey: .stakes)
            try container.encode(stake, forKey: .stake)
        }
    }

    /// Game Center 로그인 뒤 gamePlayerID ↔ 내 uid를 잇는다.
    /// 앱을 지웠다 깔면 익명 uid가 바뀌어 예전 행의 주인이 아니게 되므로, 직접 upsert하지 않고
    /// `security definer` RPC에 맡긴다 — RLS의 "내 uid 행만 고친다"를 넘어 다시 이어야 하기 때문이다.
    func upsertProfile(player: String, name: String) async {
        guard uid != nil else { return }
        do {
            _ = try await client.rpc("link_profile", params: ["p_player": player, "p_name": name]).execute()
            linkedPlayer = player
        } catch {
            linkedPlayer = nil
        }
    }

    /// 서버 `records` 뷰에서 이 키들의 줄. 키와 게임마다 한 줄이다. 읽지 못했으면 nil — 빈 배열(정말 전적이
    /// 없다)과 다르므로, 부르는 쪽이 이미 가진 값을 지우지 않게 가른다.
    func fetchRecords(players: [String]) async -> [RecordRow]? {
        try? await client.from("records").select().in("player", values: players).execute().value
    }

    /// 계정 기준 전적. 읽지 못했으면 nil.
    func fetchAccountRecords(uid: UUID) async -> [AccountRecordRow]? {
        try? await client.from("account_records").select().eq("uid", value: uid.uuidString).execute().value
    }

    /// 끝난 내 매치를 최근 순으로. RLS가 내가 낀 행만 보여준다. 읽지 못했으면 nil.
    func fetchFinished(limit: Int = 10) async -> [MatchRow]? {
        try? await client.from("matches").select().eq("status", value: "finished")
            .order("updated_at", ascending: false).limit(limit).execute().value
    }

    /// 대기·무효·이전 진행 중 방 정리. 종료 판과 진행 중 시간 경기는 서버가 보존한다.
    func deleteMatch(id: UUID) async throws {
        do {
            try await client.from("matches").delete().eq("id", value: id.uuidString).execute()
            myMatches.removeAll { $0.id == id }
        } catch { throw Self.mappedError(error) }
    }

    func fetchMatch(id: UUID) async throws -> MatchRow {
        try await client.from("matches").select().eq("id", value: id.uuidString).single().execute().value
    }

    /// 지금 이 uid로 이어서 둘 수 있는 방만 준다. `matches`는 예전 uid로 둔 판도 gamePlayerID로 이어
    /// 읽히지만(전적용 SELECT 정책) 그런 행은 갱신 정책이 막아 손댈 수 없으므로, 목록에 두면 눌러도
    /// 아무 일이 없는 죽은 줄이 된다 — 좌석 uid가 나인 행만 고른다.
    func reloadMatches() async {
        guard let uid else { return }
        let rows: LossyMatchRows? = try? await client.from("matches").select()
            .neq("status", value: "finished")
            // 3–4좌석 판은 손님 칸이 비고 좌석별 계정(seat_uids)에만 내가 있다.
            .or("host_uid.eq.\(uid.uuidString),guest_uid.eq.\(uid.uuidString),seat_uids.cs.{\(uid.uuidString)}")
            .order("updated_at", ascending: false)
            .execute().value
        myMatches = rows?.rows ?? []
    }

    /// 읽히지 않는 행 하나 때문에 이어 둘 방 목록 전체가 비지 않도록 그 행만 건너뛴다.
    struct LossyMatchRows: Decodable {
        let rows: [MatchRow]
        init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            var rows: [MatchRow] = []
            while !container.isAtEnd {
                if let row = try? container.decode(MatchRow.self) { rows.append(row) }
                else if (try? container.decode(Skipped.self)) == nil { break }
            }
            self.rows = rows
        }
        private struct Skipped: Decodable {}
    }

    enum ServiceError: LocalizedError {
        case notSignedIn, codeCollision, unsupportedGame, rulesVersionMismatch, gameMismatch, matchInProgress, cannotDelete
        case accountRequired, nicknameRequired, invalidNickname, bannedNickname, nicknameCooldown, nicknameTaken, nicknameFull
        case invalidPhoto, moderationHold, accountSuspended, deleteFailed, transferUnavailable, insufficientFunds, stakeChanged
        case roomFull, wrongPassword, notReady, notHost, roomNotFound, accountNotFound
        case invalidTitle, invalidPassword, roomPlaying, invalidRoomSetting, logSeatsMismatch, tournamentVersionMismatch
        var errorDescription: String? {
            switch self {
            case .accountRequired: "로그인해야 온라인 대전을 할 수 있다"
            case .nicknameRequired: "닉네임을 먼저 정해 주세요"
            case .invalidNickname: "닉네임은 한글·영문·숫자 2–10자다"
            case .bannedNickname: "쓸 수 없는 닉네임이다"
            case .nicknameCooldown: "닉네임은 하루에 한 번 바꿀 수 있다"
            case .nicknameTaken: "이 닉네임은 지금 번호로 쓸 수 없다"
            case .nicknameFull: "이 닉네임은 더 만들 수 없다"
            case .invalidPhoto: "이 사진은 쓸 수 없다"
            case .moderationHold: "확인 중이라 지금은 바꿀 수 없다"
            case .accountSuspended: "온라인 대전이 정지된 계정이다"
            case .insufficientFunds: "쓸 수 있는 돈이 이 방의 최대 판돈보다 적다"
            case .stakeChanged: "방의 판돈이 바뀌었다. 코드를 다시 넣어 확인해 주세요"
            case .roomFull: "방이 꽉 찼다"
            case .wrongPassword: "비밀번호가 맞지 않다"
            case .notReady: "모두 준비해야 시작할 수 있다"
            case .notHost: "방장만 할 수 있다"
            case .roomNotFound: "방을 찾을 수 없다"
            case .accountNotFound: "그 계정을 초대할 수 없다"
            case .invalidTitle: "방 제목은 1–20자다"
            case .invalidPassword: "비밀번호는 숫자 4–8자리다"
            case .roomPlaying: "이미 시작한 방이다"
            case .invalidRoomSetting: "이 방 설정은 쓸 수 없다. 앱을 업데이트해 주세요"
            case .logSeatsMismatch: "판을 열지 못했다. 앱을 업데이트해 주세요"
            case .tournamentVersionMismatch: "모두 같은 버전으로 업데이트해야 토너먼트를 시작할 수 있다"
            case .deleteFailed: "계정을 지우지 못했다. 잠시 뒤 다시 해 주세요"
            case .transferUnavailable: "이 기기의 기록을 옮길 준비를 하지 못했다. 잠시 뒤 다시 해 주세요"
            case .matchInProgress: "진행 중인 경기가 있습니다. 그 경기를 먼저 끝내 주세요."
            case .cannotDelete: "시작된 경기나 끝난 경기는 지울 수 없습니다."
            case .notSignedIn: "로그인되지 않았다"
            case .codeCollision: "방 코드를 만들지 못했다"
            case .unsupportedGame: "아직 지원하지 않는 게임입니다."
            case .rulesVersionMismatch: "상대와 게임 규칙 버전이 다릅니다. 두 기기 모두 최신 버전으로 업데이트한 뒤 새 방을 만들어 주세요."
            case .gameMismatch: "다른 게임의 방 코드입니다. 같은 게임을 선택한 뒤 다시 들어가 주세요."
            }
        }
    }

    private struct NewMatch: Encodable {
        let code: String
        let hostUid: UUID
        let hostName: String
        let log: JSONValue
        let game: String
        let hostPlayer: String?
        /// 판돈. 서버가 방을 만드는 순간 방장의 돈을 묶는다. 없으면 돈 없이 둔다.
        let stake: Int?
        let opening = OpeningStatus.initial
        enum CodingKeys: String, CodingKey {
            case code, log, game, opening, stake
            case hostUid = "host_uid", hostName = "host_name"
            case hostPlayer = "host_player"
        }
    }
}

/// 새 표를 받는 별도 클라이언트의 세션 저장소. 기기 세션을 덮지 않도록 메모리에만 둔다.
final class EphemeralAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}
