import Foundation
import GameCore
import GameBots
import Observation
import YachtCore
import YachtBot

/// 앱 조립을 한 곳에 모은다. 씬(DiceStage)은 무겁고 게임마다 같으므로 한 번만 만든다.
@MainActor
@Observable
final class AppContainer {
    enum Status {
        case hub
        case menu(GameID)
        /// 그 게임의 로비와, 앉아 있는 대기실.
        case lobby(GameID)
        case room(GameID)
        /// 예전 방 코드 흐름을 확인하는 시험 전용 진입점이다.
        case codeMenu(GameID)
        case playing(GameSession)
        case playingOmok(OnlineMatch<Omok>)
        case playingCupPong(OnlineMatch<CupPong>)
        case playingAlkkagi(OnlineMatch<Alkkagi>)
        case playingArchery(OnlineMatch<Archery>)
        case playingMatgo(OnlineMatch<Matgo>)
        /// 서버가 패를 쥐는 온라인 맞고.
        case playingMatgoOnline(MatgoOnlineMatch)
        case playingSeotdaOnline(SeotdaOnlineMatch)
        /// 서버가 굴리는 온라인 뱀주사위(2–4좌석).
        case playingSnakesOnline(SnakesOnlineMatch)
        /// 기기 안에서 도는 섯다 컴퓨터 대전(2–4인).
        case playingSeotda(SeotdaLocalMatch)
        /// 기기 안에서 도는 뱀주사위 컴퓨터 대전(2–4인).
        case playingSnakes(SnakesLocalMatch)
        /// 기기 안에서 도는 사과 게임(혼자 또는 컴퓨터 1–3명).
        case playingApple(AppleLocalMatch)
        /// 서버가 판을 쥐는 온라인 사과 게임(2–4좌석, 모두 같은 판을 동시에 푼다).
        case playingAppleOnline(AppleOnlineMatch)
        /// 4인 토너먼트의 추첨·대진표·탈락·우승 화면. 대진 판은 위의 판 상태로 열리고 끝나면 여기로 돌아온다.
        case tournament(GameID)
        case failed(String)
    }

    private(set) var status: Status
    /// 메뉴의 "이어하기"에 보여줄 저장된 판.
    private(set) var savedRecord: MatchRecord?

    private let store: MatchStore
    private let stage: DiceStage?
    let gameCenter: GameCenterService
    let supabase: SupabaseService
    let records: RecordsStore
    let account: AccountSession
    let profiles: ProfileStore
    let wallet: WalletStore
    /// 오늘의 미션. 화면은 목록(`missions`)·오늘 받은 것(`done`)·방금 받은 것(`recent`)을 읽는다.
    let missions: MissionStore
    /// 미션 서버가 고정 대역인가(`-fake…` 인자). 고정 판은 표가 없어도 컴퓨터 판의 미션을 청구한다.
    private let fixtureMissions: Bool
    /// `-fakeMissionAward <id>`가 달성을 띄우기까지의 시간. 시험이 줄인다.
    @ObservationIgnored var fixtureAwardDelay: Duration = .seconds(2)
    @ObservationIgnored private let fixtureMissionAward: String?
    let rooms: RoomStore
    /// 토너먼트 상태·대진 판·응원 채널. 고정 대기실이면 고정 토너먼트다.
    let tournaments: any TournamentBackend
    /// 온라인 판의 좌석 보유금(`match_balances`). 고정 판·고정 화면(`-fake…`)이면 눈에 띄는 고정 값이다.
    let seatMoneyBackend: any SeatMoneyBackend
    /// 지금 따라가는 토너먼트. 대기실로 나가도 멈춘 채 남아 "토너먼트로 돌아가기"로 다시 들어오면 같은 세션을 쓴다.
    private(set) var tournament: TournamentSession?
    /// 지금 화면의 판이 토너먼트 대진 판이면 그 id. 메뉴로 갈 때 대기실 대신 토너먼트 화면으로 간다.
    private var tournamentMatchID: UUID?
    /// 메뉴로 나온 내 대진 판. 세션이 아직 그 판을 가리켜도(서버를 다시 읽기 전) 다시 열지 않는다.
    private var leftTournamentMatches: Set<UUID> = []
    /// 몇 번 다시 읽어도 행을 읽지 못해 열지 못한 대진 판. 토너먼트 화면이 이 판에 "판으로" 단추를 보인다.
    private(set) var tournamentMatchUnavailable: UUID?
    /// 대진 판 행을 읽는 횟수와 그 사이 간격. 시험이 간격을 줄인다.
    @ObservationIgnored let tournamentMatchRetries = 3
    @ObservationIgnored var tournamentMatchRetryInterval: Duration = .milliseconds(800)
    private let fixtureRooms: Bool
    /// UI 테스트는 GameKit 로그인 창이 뜨면 진행하지 못한다. `-noGameCenter`면 인증을 건너뛴다.
    private let skipGameCenter: Bool
    /// UI 테스트는 컴퓨터의 생각 시간을 기다리지 않는다. `-instantComputer`면 바로 둔다.
    private let instantComputer: Bool
    private let openingTiming: OpeningTiming
    private let openingHand: Hand?
    private let openingChoice: Bool?
    /// 로그인·신원 잇기를 이미 마쳤는가. 허브는 돌아올 때마다 `bootstrap()`을 부른다.
    private var bootstrapped = false
    /// 온라인 매치를 열지 못한 이유. 온라인 메뉴가 보여준다.
    private(set) var onlineError: String?
    /// 신고 푸시를 눌러 관리 화면을 열지.
    var showAdmin = false

    var currentStage: DiceStage? { stage }

    /// `roomBackend`·`seatMoneyBackend`·`missionBackend`는 시험이 대기실 서버, 보유금 서버, 미션 서버를 바꿔 끼우는 자리다.
    /// 없으면 인자에 따라 고정 값이나 Supabase를 쓴다. `missionDefaults`는 미션 청구 대기를 남기는 곳이다.
    init(store: MatchStore = .default, seotdaStore: SeotdaSaveStore = SeotdaSaveStore(),
         snakesStore: SnakesSaveStore = SnakesSaveStore(),
         arguments: [String] = ProcessInfo.processInfo.arguments,
         roomBackend: (any RoomBackend)? = nil, seatMoneyBackend: (any SeatMoneyBackend)? = nil,
         missionBackend: (any MissionBackend)? = nil, missionDefaults: UserDefaults = .standard) {
        self.store = store
        self.seotdaStore = seotdaStore
        self.snakesStore = snakesStore
        let gameCenter = GameCenterService()
        let supabase = SupabaseService()
        self.gameCenter = gameCenter
        self.supabase = supabase
        self.records = RecordsStore(service: supabase, gameCenter: gameCenter)
        let account = AccountSession(service: supabase, arguments: arguments)
        self.account = account
        // 고정 지갑은 계정이 있는 것으로 보고 그린다.
        let fixtureWallet = FixtureWalletBackend.wanted(arguments) ? FixtureWalletBackend(arguments: arguments) : nil
        let wallet = WalletStore(backend: fixtureWallet ?? supabase,
                                 isAccount: fixtureWallet != nil ? { true } : { [weak account] in account?.isSignedIn ?? false })
        self.wallet = wallet
        // 고정 화면(`-fake…`)은 미션도 고정 서버로 돌아 계정이 있는 것으로 보고, `-fakeMissionsSignedOut`만 로그인 전이다.
        let fixtureMissions = missionBackend == nil && FixtureMissionBackend.wanted(arguments)
        self.fixtureMissions = fixtureMissions
        self.fixtureMissionAward = fixtureMissions ? FixtureMissionBackend.award(arguments) : nil
        let signedOutMissions = FixtureMissionBackend.signedOut(arguments)
        let missions = MissionStore(
            backend: missionBackend ?? (fixtureMissions ? FixtureMissionBackend(arguments: arguments, wallet: fixtureWallet) : supabase),
            isAccount: missionBackend != nil ? { true } : fixtureMissions ? { !signedOutMissions }
                : { [weak account] in account?.isSignedIn ?? false },
            owner: missionBackend != nil || fixtureMissions ? { nil } : { [weak supabase] in supabase?.uid?.uuidString },
            defaults: missionDefaults)
        missions.onBalance = { [weak wallet] balance in wallet?.noteBalance(balance) }
        self.missions = missions
        self.fixtureRooms = roomBackend == nil && FixtureRoomBackend.wanted(arguments)
        self.rooms = RoomStore(backend: roomBackend ?? (fixtureRooms ? FixtureRoomBackend(arguments: arguments) : supabase))
        self.tournaments = fixtureRooms ? FixtureTournamentBackend(arguments: arguments) : supabase
        if let seatMoneyBackend {
            self.seatMoneyBackend = seatMoneyBackend
        } else if arguments.contains(where: { $0.hasPrefix("-fake") }) {
            self.seatMoneyBackend = FixtureSeatMoneyBackend()
        } else {
            self.seatMoneyBackend = supabase
        }
        // 고정 화면에서는 서버 세션이 없으므로 내 좌석에도 아바타가 보이도록 고정 uid를 쓴다.
        let fixtureProfiles = FixtureProfileBackend.wanted(arguments)
        let fixtureMe = UUID(uuidString: "00000000-0000-4000-8000-00000000f1f1")!
        self.profiles = ProfileStore(backend: fixtureProfiles ? FixtureProfileBackend(arguments: arguments) : supabase,
                                     myUid: { [weak supabase] in supabase?.uid ?? (fixtureProfiles ? fixtureMe : nil) })
        self.skipGameCenter = arguments.contains("-noGameCenter")
        self.instantComputer = arguments.contains("-instantComputer")
        self.openingTiming = OpeningTiming.fromLaunchArguments(arguments)
        func argument(_ key: String) -> String? {
            guard let i = arguments.firstIndex(of: key), arguments.indices.contains(i + 1) else { return nil }
            return arguments[i + 1]
        }
        self.openingHand = ["rock": Hand.rock, "paper": .paper, "scissors": .scissors][argument("-openingComputerHand") ?? ""]
        self.openingChoice = ["first": true, "second": false][argument("-openingComputerChoice") ?? ""]
        self.snakesSeed = argument("-snakesSeed").flatMap(UInt64.init)
        // UI 테스트가 깨끗한 상태에서 시작할 수 있게 한다
        if arguments.contains("-resetMatch") {
            try? store.clear()
            seotdaStore.clear()
            snakesStore.clear()
        }
        savedSeotda = seotdaStore.load()
        savedSnakes = snakesStore.load()
        if arguments.contains("-resetSafetyHint") { UserDefaults.standard.removeObject(forKey: "hasSeenOnlineSafetyHint") }
        do {
            stage = DiceStage(library: try TrajectoryLibrary.bundled())
            status = .hub
        } catch {
            stage = nil
            status = .failed("주사위 데이터를 읽지 못했습니다: \(error)")
        }
        savedRecord = store.load()
        PushRegistration.shared.currentMatchID = { [weak self] in
            guard let self else { return nil }
            let mode: GameMode
            switch self.status {
            case .playing(let session): mode = session.record.mode
            case .playingOmok(let match): mode = match.mode
            case .playingCupPong(let match): mode = match.mode
            case .playingAlkkagi(let match): mode = match.mode
            case .playingArchery(let match): mode = match.mode
            case .playingMatgo(let match): mode = match.mode
            case .playingMatgoOnline(let match): return match.matchID
            case .playingSeotdaOnline(let match): return match.matchID
            case .playingSnakesOnline(let match): return match.matchID
            case .playingAppleOnline(let match): return match.matchID
            default: return nil
            }
            guard case .online(let id) = mode else { return nil }
            return UUID(uuidString: id)
        }
        account.afterSignIn = { [weak self] in await self?.refreshAfterAccountChange() }
        PushRegistration.shared.onOpenAdmin = { [weak self] in self?.status = .hub; self?.showAdmin = true }
        PushRegistration.shared.onOpenInvite = { [weak self] id in Task { await self?.openInvites(focus: id) } }
        PushRegistration.shared.onInviteArrived = { [weak self] in Task { await self?.rooms.loadInvites() } }
        PushRegistration.shared.onOpenMatch = { [weak self] id in
            Task { await self?.openOnlineMatchID(id) }
        }
        if arguments.contains("-fakeOnlineMenu") { status = .menu(.yacht) }
        if let raw = argument("-fakeOnlineClock"), let game = GameID(rawValue: raw) {
            openFakeOnlineClock(game: game, scenario: argument("-fakeClockScenario") ?? "turn")
        }
        if arguments.contains("-fakeOmokNearWin") { startOmokNearWin() }
        if arguments.contains("-fakeMatgoOnline") { openFakeMatgoOnline() }
        if arguments.contains("-fakeSeotdaOnline") { openFakeSeotdaOnline() }
        if arguments.contains("-fakeSnakesOnline") { openFakeSnakesOnline() }
        if arguments.contains("-fakeAppleOnline") { openFakeAppleOnline(arguments: arguments) }
        if let scenario = argument("-fakeGroupMatch") { openFakeGroupMatch(scenario: scenario) }
        if arguments.contains("-fakeRoom") {
            // 작은 화면 시험에서 같은 고정 방의 허브 복귀 카드도 확인한다.
            if !arguments.contains("-fakeRoomHub") {
                status = .room(argument("-fakeRoom") == "tournament" ? .archery : .yacht)
            }
            Task { [rooms] in await rooms.resume(FixtureRoomBackend.roomID) }
        }
        if let raw = argument("-openCodeMenu"), let game = GameID(rawValue: raw) { status = .codeMenu(game) }
        if fixtureMissionAward != nil { showFixtureMissionAward() }
    }

    /// UI 시험 전용(`-fakeMissionAward <id>`): 잠시 뒤 그 미션을 이룬 것으로 청구해 `missions.recent`에 달성이 들어오게 한다.
    func showFixtureMissionAward() {
        guard let id = fixtureMissionAward else { return }
        Task { [weak self] in
            guard let delay = self?.fixtureAwardDelay else { return }
            try? await Task.sleep(for: delay)
            self?.missions.achieve([id], evidence: .ticket(UUID()))
        }
    }

    /// 허브가 뜰 때마다 부른다. 로그인과 신원 잇기는 처음 한 번뿐이고, 전적만 매번 다시 읽는다.
    /// Game Center 로그인은 선택이라 실패해도 나머지는 그대로 돈다.
    func bootstrap() async {
        if !bootstrapped {
            await supabase.restoreSession()
            if !skipGameCenter { await gameCenter.authenticate() }
            await linkGameCenterIfAccount()
            bootstrapped = true
        }
        await records.reload()
        await wallet.refresh()
        await missions.refresh()
        // 앱을 다시 열었을 때 앉아 있던 대기실을 찾아 허브에서 돌아갈 수 있게 한다.
        if account.isSignedIn { await rooms.loadMine() }
    }

    /// Game Center 식별자는 계정에만 잇는다. 익명 세션에 새로 이으면 나중에 계정으로 옮길 수 없는 연결이 생긴다.
    private func linkGameCenterIfAccount() async {
        guard supabase.isAccount, let id = gameCenter.playerID, let name = gameCenter.displayName else { return }
        await supabase.upsertProfile(player: id, name: name)
    }

    /// 로그인·로그아웃으로 계정이 바뀐 뒤 푸시 토큰·Game Center 연결·전적을 새 계정에 맞춘다.
    private func refreshAfterAccountChange() async {
        await PushRegistration.shared.accountChanged()
        await linkGameCenterIfAccount()
        await records.reload()
        await wallet.refresh()
        await missions.refresh()
    }

    // MARK: 미션

    /// 메뉴에서 연 컴퓨터 판이 이룬 미션을 그 판의 컴퓨터 표를 근거로 알린다. 표가 없는 판(로그인하지 않았거나 표를 받지 못한 판)은
    /// 세지 않는다. `WalletStore.finishComputerGame`이 표를 지우기 전에 불러야 한다. 고정 판은 표가 없어도 청구한다.
    private func achieveComputerMissions(_ ids: Set<String>, game: String) {
        guard !ids.isEmpty else { return }
        if let ticket = wallet.computerTicket(game: game) { missions.achieve(ids, evidence: .ticket(ticket)) }
        else if fixtureMissions { missions.achieve(ids, evidence: .ticket(UUID())) }
    }

    /// 새 판을 열 때 앞 판을 접고 앞 판의 달성 표시를 치운다.
    private func openGame() {
        stopCurrentGame()
        missions.clearRecent()
    }

    /// 끝난 온라인 판의 결과를 지갑에 보고하고 결과 카드가 볼 돈을 읽는다. 로컬 판은 그냥 지나간다.
    /// 메뉴에서 연 컴퓨터 판과 온라인 판은 그 판이 이룬 미션도 알린다(대기실의 컴퓨터 판·관전·같은 기기 대전은 세지 않는다).
    func trackMoney<G: MissionGame>(_ match: OnlineMatch<G>) async {
        // 관전한 남의 대진 판은 보고하지 않는다(서버도 대국자의 보고만 받는다).
        if match.isSpectating { return }
        if case .versusBot = match.mode, roomGame != nil { await rooms.finishBot(); return }
        if case .versusBot = match.mode {
            let human = match.participants.firstIndex(where: \.isHuman) ?? 0
            // 표 받기가 끝난 뒤, 컴퓨터 보상 청구가 표를 지우기 전에 미션의 근거로 잡는다.
            await ticketTask?.value
            achieveComputerMissions(MissionReport.finished(match), game: G.id)
            await wallet.finishComputerGame(won: match.outcome == .win(seat: human))
            return
        }
        guard case .online(let id) = match.mode, let uuid = UUID(uuidString: id) else { return }
        missions.achieve(MissionReport.finished(match), evidence: .match(uuid))
        let outcome: LocalOutcome = switch match.outcome {
        case .win(let seat)?: .win(seat: seat)
        case .draw?: .draw
        case nil: .unfinished
        }
        await wallet.track(match: uuid, outcome: outcome, serverEnded: match.serverEnd != nil)
    }

    func trackMoney(_ session: GameSession) async {
        if case .versusBot = session.record.mode, roomGame != nil { await rooms.finishBot(); return }
        if case .versusBot = session.record.mode {
            let human = session.participants.firstIndex(where: \.isHuman) ?? 0
            await ticketTask?.value
            achieveComputerMissions(MissionReport.finished(session), game: GameID.yacht.rawValue)
            await wallet.finishComputerGame(won: session.visibleState.phase == .finished && session.winnerSeat == human)
            return
        }
        guard case .online(let id) = session.record.mode, let uuid = UUID(uuidString: id) else { return }
        missions.achieve(MissionReport.finished(session), evidence: .match(uuid))
        let outcome: LocalOutcome
        if let end = session.serverEnd { outcome = end.winnerSeat.map { .win(seat: $0) } ?? .draw }
        else if session.visibleState.phase == .finished {
            outcome = .yacht(session.visibleState, people: session.participants.indices.filter { !session.participants[$0].isBot })
        }
        else { outcome = .unfinished }
        await wallet.track(match: uuid, outcome: outcome, serverEnded: session.serverEnd != nil)
    }

    /// 지금 보고 있는 게임. 허브에 있거나 열 수 없는 상태면 nil.
    var currentGame: GameID? {
        switch status {
        case .menu(let game), .lobby(let game), .room(let game), .codeMenu(let game), .tournament(let game): game
        case .playing: .yacht
        case .playingOmok: .omok
        case .playingCupPong: .cuppong
        case .playingAlkkagi: .alkkagi
        case .playingArchery: .archery
        case .playingMatgo, .playingMatgoOnline: .matgo
        case .playingSeotda, .playingSeotdaOnline: .seotda
        case .playingSnakes, .playingSnakesOnline: .snakes
        case .playingApple, .playingAppleOnline: .apple
        default: nil
        }
    }

    /// 지금 계정의 uid. 고정 대기실 화면에서는 고정 uid다.
    var myUid: UUID? { fixtureRooms ? FixtureRoomBackend.me : supabase.uid }

    /// 대기실에서 연 판의 게임. 판이 끝나거나 메뉴로 나가면 같은 대기실로 돌아온다.
    private(set) var roomGame: GameID?

    /// 대기실의 방장이 시작을 누른다. 사람끼리면 서버가 연 판을, 컴퓨터가 앉았으면 돈 없는 로컬 컴퓨터 판을 연다.
    func startRoom() async throws {
        guard let room = rooms.room, let game = GameID(rawValue: room.game) else { return }
        // 서버는 받은 첫 로그를 그대로 판 행에 담으므로 방 인원만큼의 좌석으로 보낸다.
        let started: RoomStartResponse?
        do { started = try await rooms.start(log: try SupabaseService.initialLog(for: room.game, playerCount: room.capacity)) }
        catch SupabaseService.ServiceError.rulesVersionMismatch where RoomCapacity.isTournament(game: game, capacity: room.capacity) {
            // 토너먼트는 사람 좌석의 규칙 버전이 방장의 첫 로그와 모두 같아야 시작한다. 상대 한 명이 아니라 모두가 업데이트해야 한다.
            throw SupabaseService.ServiceError.tournamentVersionMismatch
        }
        switch started {
        case .match(let row)?:
            // 고정 대기실의 3–4인 시작은 서버 없이 고정 판으로 열되, 실제 서버처럼 앱이 보낸 첫 로그를 쓴다(UI 시험).
            if fixtureRooms, row.seatCount > 2 { openFakeGroupMatch(scenario: "opening", roomID: row.roomId, startedLog: row.log) }
            else { _ = openSupabaseMatch(row) }
        case .bot(let level, let venue)?:
            roomGame = game
            startRoomBotGame(game, level: BotDifficulty(rawValue: level) ?? .normal, archeryVenue: venue)
        case .snakesBots(let computers, let map)?:
            roomGame = game
            startRoomSnakesBot(computers: computers, map: map)
        case .bots(let levels)? where game == .seotda:
            roomGame = game
            startRoomSeotdaBot(levels: levels.map { BotDifficulty(rawValue: $0) ?? .normal })
        case .bots(let levels)?:
            roomGame = game
            startRoomGroupBotGame(levels: levels)
        case .tournament(let state)?:
            await openTournament(state.id, game: game, initial: state, showDraw: true)
        case nil: break
        }
    }

    /// 손님 쪽: 방장이 시작해 방에 판이나 토너먼트가 생기면 그것을 연다. 대기실의 "판으로"도 이 길이다.
    func followRoomMatch() async {
        guard let room = rooms.room, room.isPlaying else { return }
        if let id = room.currentTournament, let game = GameID(rawValue: room.game) {
            await openTournament(id, game: game, initial: nil, showDraw: true)
            return
        }
        guard let id = room.currentMatch, let row = try? await supabase.fetchMatch(id: id) else { return }
        _ = openSupabaseMatch(row)
    }

    // MARK: 토너먼트

    /// 토너먼트 화면으로 간다. 같은 토너먼트면 세션을 다시 쓴다(추첨을 다시 보이지 않는다).
    func openTournament(_ id: UUID, game: GameID, initial: TournamentState?, showDraw: Bool) async {
        guard let uid = myUid else { onlineError = "로그인되지 않았다"; return }
        attachTournament(id, game: game, localUid: uid, initial: initial, showDraw: showDraw)
        stopCurrentGame()
        tournamentMatchID = nil
        roomGame = game
        status = .tournament(game)
        if initial == nil { await tournament?.refresh() }
    }

    private func attachTournament(_ id: UUID, game: GameID, localUid: UUID, initial: TournamentState?, showDraw: Bool) {
        if tournament?.id != id {
            tournament?.stop()
            let session = TournamentSession(id: id, game: game, localUid: localUid, backend: tournaments, initial: initial, showDraw: showDraw)
            tournament = session
            session.onCompleted = { [weak self, weak session] in
                guard let self, let session, self.tournament === session else { return }
                self.showTournamentResultIfSpectating()
            }
            leftTournamentMatches = []
            tournamentMatchUnavailable = nil
        }
        tournament?.start()
    }

    /// 토너먼트 화면이 단계에 따라 대진 판을 연다. 화면을 떠났거나 이미 끝내고 나온 내 판이면 열지 않는다.
    /// 행을 읽지 못하면 짧은 간격으로 몇 번 다시 읽고, 그래도 안 되면 `tournamentMatchUnavailable`에 남겨 화면이 다시 열 길을 보인다.
    func openTournamentMatch(_ id: UUID, spectating: Bool) async -> Bool {
        guard case .tournament = status else { return false }
        if !spectating, leftTournamentMatches.contains(id) { await tournament?.refresh(); return false }
        var fetched: MatchRow?
        for attempt in 0..<tournamentMatchRetries {
            if attempt > 0 {
                try? await Task.sleep(for: tournamentMatchRetryInterval)
                // 단계가 바뀌어 화면이 다른 판을 열러 갔거나 토너먼트 화면을 떠났으면 그만둔다.
                guard !Task.isCancelled, case .tournament = status else { return false }
            }
            fetched = try? await tournaments.match(id)
            if fetched != nil { break }
        }
        guard let row = fetched else {
            tournamentMatchUnavailable = id
            onlineError = "대진 판을 읽지 못했다"
            return false
        }
        if tournamentMatchUnavailable == id { tournamentMatchUnavailable = nil }
        guard case .tournament = status else { return false }
        if !spectating, row.isFinished || row.isAbandoned {
            leftTournamentMatches.insert(id)
            await tournament?.refresh()
            return false
        }
        if fixtureRooms { return openFakeOnlineClock(row: row, localUid: FixtureRoomBackend.me, spectating: spectating) != nil }
        return openSupabaseMatch(row, spectating: spectating)
    }

    /// 관전 중이던 판은 서버의 확정된 우승·무효 화면으로 옮긴다. 대기실 복귀는 사용자가 고른다.
    private func showTournamentResultIfSpectating() {
        guard let tournament, tournament.step == .finished || tournament.step == .void,
              tournamentBoard()?.spectating == true else { return }
        stopCurrentGame()
        tournamentMatchID = nil
        status = .tournament(tournament.game)
    }

    /// 토너먼트 세션을 멈추고 같은 대기실로 간다.
    func leaveTournament() {
        let game = tournament?.game ?? currentGame ?? .archery
        tournament?.stop()
        stopCurrentGame()
        tournamentMatchID = nil
        roomGame = nil
        status = .room(game)
    }

    /// 그 판의 대진 머리띠. 토너먼트 판이 아니면 nil.
    func tournamentContext(matchID: String) -> TournamentMatchContext? {
        UUID(uuidString: matchID).flatMap { tournament?.context(for: $0) }
    }

    /// 지금 화면의 대진 판: 관전인가, 끝났는가, 기권하기.
    private func tournamentBoard() -> (spectating: Bool, finished: Bool, leave: @MainActor () async -> Void)? {
        guard let id = tournamentMatchID?.uuidString else { return nil }
        func board<G: Game>(_ match: OnlineMatch<G>) -> (spectating: Bool, finished: Bool, leave: @MainActor () async -> Void)? {
            guard match.mode == .online(matchID: id) else { return nil }
            return (match.isSpectating, match.outcome != nil, { await match.leave() })
        }
        switch status {
        case .playingOmok(let match): return board(match)
        case .playingArchery(let match): return board(match)
        case .playingAlkkagi(let match): return board(match)
        default: return nil
        }
    }

    /// 내 대진 판이 아직 끝나지 않았다. 이때 메뉴로 가면 기권이므로 나가기 확인 팝업이 이 값을 본다.
    var tournamentMatchInProgress: Bool {
        guard let board = tournamentBoard() else { return false }
        return !board.spectating && !board.finished
    }

    /// 3–4인 요트 방에 사람이 나 하나뿐이면 컴퓨터 여럿과 로컬로 둔다. 돈은 없고, 선공은 무작위·시계 방향이다.
    private func startRoomGroupBotGame(levels: [String]) {
        let bots = levels.map { BotDifficulty(rawValue: $0) ?? .normal }
        var log = MatchLog.awaitingOpening(playerCount: bots.count + 1)
        log.open(.init(firstSeat: Int.random(in: 0...bots.count), seed: .random(in: .min ... .max)))
        try? store.clear()
        savedRecord = nil
        launch(MatchRecord(mode: .versusBot(bots.first ?? .normal), participants: [.human(name: "나")] + bots.map { .bot($0) }, log: log))
    }

    private func startRoomBotGame(_ game: GameID, level: BotDifficulty, archeryVenue: String?) {
        switch game {
        case .yacht: startGame(mode: .versusBot(level))
        case .omok: startOmokBot(level)
        case .cuppong: startCupPongBot(level)
        case .alkkagi: startAlkkagiBot(level)
        case .archery: startArcheryBot(level, venue: archeryVenue ?? "random")
        case .matgo: startMatgoBot(level)
        // 섯다 방의 사람 하나와 컴퓨터는 기기 안 판으로 연다(보상 없음).
        case .seotda: startRoomSeotdaBot(levels: [level])
        // 뱀주사위 방은 21b에서 연다.
        case .snakes: break
        // 사과 게임 방에는 컴퓨터 좌석이 없다.
        case .apple: break
        }
    }

    /// 받은 초대의 수락·거절 팝업. 허브의 초대 아이콘이나 초대 알림이 열고, 어느 화면 위에서든 뜬다.
    private(set) var showingInvites = false
    private var focusedInvite: UUID?

    /// 팝업이 보이는 초대. 알림으로 연 초대가 아직 있으면 그 초대를, 아니면 가장 먼저 온 초대를 보인다.
    var shownInvite: RoomInvite? {
        rooms.invites.first { $0.id == focusedInvite } ?? rooms.invites.first
    }

    func openInvites(focus: UUID? = nil) async {
        await rooms.loadInvites()
        focusedInvite = focus
        showingInvites = true
    }

    func closeInvites() {
        showingInvites = false
        focusedInvite = nil
    }

    /// 수락하면 하던 판을 접고 그 대기실로 간다. 거절하면 다음 초대를 보이고, 없으면 닫는다.
    func respondInvite(_ invite: RoomInvite, accept: Bool) async throws {
        if accept {
            // 판돈을 건 판을 말없이 버리지 않게, 진행 중인 온라인 판이 있거나 토너먼트에 남아 있으면 수락하지 않는다.
            if onlineMatchInProgress || tournament?.isStillIn == true { throw SupabaseService.ServiceError.matchInProgress }
            // 대기실에서 연 컴퓨터 판이면 그 방을 먼저 대기로 돌린다. 토너먼트 중인 방은 서버가 돌린다.
            if roomGame != nil, rooms.room?.isPlaying == true, rooms.room?.currentMatch == nil, rooms.room?.currentTournament == nil {
                await rooms.finishBot()
            }
        }
        try await rooms.respond(invite, accept: accept)
        if focusedInvite == invite.id { focusedInvite = nil }
        guard accept, let game = GameID(rawValue: invite.game) else {
            if rooms.invites.isEmpty { closeInvites() }
            return
        }
        closeInvites()
        stopCurrentGame()
        roomGame = nil
        tournament?.stop(); tournament = nil; tournamentMatchID = nil
        showRoom(game)
    }

    /// 지금 화면이 아직 끝나지 않은 온라인 판인가.
    private var onlineMatchInProgress: Bool {
        func live<G: Game>(_ match: OnlineMatch<G>) -> Bool {
            if case .online = match.mode { return match.outcome == nil }
            return false
        }
        switch status {
        case .playing(let session):
            guard case .online = session.record.mode else { return false }
            return session.serverEnd == nil && session.visibleState.phase != .finished
        case .playingOmok(let match): return live(match)
        case .playingCupPong(let match): return live(match)
        case .playingAlkkagi(let match): return live(match)
        case .playingArchery(let match): return live(match)
        case .playingMatgo(let match): return live(match)
        case .playingMatgoOnline(let match): return !match.isFinished
        case .playingSeotdaOnline(let match): return !match.isFinished
        case .playingSnakesOnline(let match): return !match.isFinished
        case .playingAppleOnline(let match): return !match.isFinished
        default: return false
        }
    }

    /// 게임 메뉴의 "온라인"이 연다. 로그인과 닉네임은 로비가 묻는다.
    func showLobby(_ game: GameID) {
        status = .lobby(game)
    }

    /// 방을 만들거나 들어가면 대기실로 간다.
    func showRoom(_ game: GameID) {
        status = .room(game)
    }

    /// 허브에서 게임 하나를 고른다.
    func showMenu(_ game: GameID) {
        reloadSaves()
        status = .menu(game)
    }

    func returnToHub() {
        stopCurrentGame()
        reloadSaves()
        status = .hub
    }

    /// 메뉴의 이어 하기 카드가 읽는 저장을 모두 다시 읽는다. 판 도중 초대로 로비·대기실에 갔다가 돌아와도 카드가 보인다.
    private func reloadSaves() {
        savedRecord = store.load()
        reloadSavedSeotda()
        savedSnakes = snakesStore.load()
    }

    /// 푸시 알림을 탭했을 때. 행을 읽어 연다. 이미 그 판을 플레이 중이면 세션을 새로 만들지 않는다.
    func openOnlineMatchID(_ id: UUID) async {
        if case .playing(let session) = status, session.record.mode == .online(matchID: id.uuidString) { return }
        if case .playingOmok(let match) = status, match.mode == .online(matchID: id.uuidString) { return }
        if case .playingCupPong(let match) = status, match.mode == .online(matchID: id.uuidString) { return }
        if case .playingAlkkagi(let match) = status, match.mode == .online(matchID: id.uuidString) { return }
        if case .playingArchery(let match) = status, match.mode == .online(matchID: id.uuidString) { return }
        if case .playingMatgo(let match) = status, match.mode == .online(matchID: id.uuidString) { return }
        if case .playingMatgoOnline(let match) = status, match.matchID == id { return }
        if case .playingSeotdaOnline(let match) = status, match.matchID == id { return }
        if case .playingSnakesOnline(let match) = status, match.matchID == id { return }
        if case .playingAppleOnline(let match) = status, match.matchID == id { return }
        if supabase.uid == nil { await supabase.restoreSession() }
        guard let row = try? await supabase.fetchMatch(id: id) else {
            onlineError = "매치를 읽지 못했다"
            return
        }
        openSupabaseMatch(row)
    }

    func startGame(mode: GameMode) {
        try? store.clear()
        savedRecord = nil
        if case .versusBot(let difficulty) = mode, roomGame == nil { beginComputerTicket(game: "yacht", level: difficulty) }
        launch(MatchRecord(mode: mode))
    }

    /// 저장된 판을 이어한다. v3부터 저장 파일이 요트 아닌 게임의 기록일 수 있어 게임별로 가른다.
    func resumeSavedGame() {
        guard let record = savedRecord ?? store.load() else { return }
        switch GameID(rawValue: record.game) {
        case .yacht: launch(record)
        case .omok: if !launchOmok(record, transport: nil) { discardSavedGame() }
        case .cuppong: if !launchCupPong(record, transport: nil) { discardSavedGame() }
        case .alkkagi: if !launchAlkkagi(record, transport: nil) { discardSavedGame() }
        case .archery: if !launchArchery(record, transport: nil) { discardSavedGame() }
        case .matgo: if !launchMatgo(record) { discardSavedGame() }
        default: return
        }
    }

    /// 열 수 없는 저장을 지우고 허브로 돌린다. 남겨 두면 눌러도 아무 일이 없는 "이어하기"가 계속 뜬다.
    private func discardSavedGame() {
        try? store.clear()
        savedRecord = nil
        status = .hub
    }

    /// 3–4인 온라인 판이 아직 끝나지 않았고 내가 빠지지 않았다. 이때 판을 떠나면 그 판에서 빠지므로, 나가기 확인 팝업이 이 값을 본다.
    var groupMatchInProgress: Bool {
        guard case .playing(let session) = status else { return false }
        return session.isGroupInProgress
    }

    func returnToMenu() {
        // 3–4인 판 도중 나가면 서버에 알려 나를 빠짐으로 두고(나머지는 이어 둔다) 같은 대기실로 간다. 2인 판은 지금처럼 이어할 수 있게 둔다.
        if case .playing(let session) = status, session.isGroupInProgress {
            Task { await session.leave() }
        }
        // 토너먼트 대진 판: 관전이면 대기실로, 내 판이면 (끝나지 않았으면 기권하고) 토너먼트 화면으로 간다.
        if let tournament, let board = tournamentBoard() {
            if board.spectating {
                if board.finished {
                    Task { [weak self] in
                        await tournament.refresh()
                        self?.showTournamentResultIfSpectating()
                    }
                } else { leaveTournament() }
                return
            }
            if !board.finished { Task { await board.leave() } }
            if let id = tournamentMatchID { leftTournamentMatches.insert(id) }
            stopCurrentGame()
            tournamentMatchID = nil
            status = .tournament(tournament.game)
            tournament.start()
            Task { await tournament.refresh() }
            return
        }
        let game = currentGame ?? .yacht
        // 대기실에서 연 판이면 같은 대기실로 돌아간다. 컴퓨터 판을 도중에 나가도 방은 대기로 돌린다.
        if let roomGame, rooms.room != nil {
            stopCurrentGame()
            self.roomGame = nil
            // 컴퓨터 판은 대기실에 매인 판이라 메뉴의 이어하기로 남기지 않는다.
            if rooms.room?.currentMatch == nil { try? store.clear(); savedRecord = nil }
            // 토너먼트 중인 방은 대진이 끝나면 서버가 대기로 돌린다.
            if rooms.room?.isPlaying == true, rooms.room?.currentMatch == nil, rooms.room?.currentTournament == nil {
                Task { await rooms.finishBot() }
            }
            status = .room(roomGame)
            return
        }
        stopCurrentGame()
        reloadSaves()
        status = .menu(game)
    }

    /// 한 기기에서 번갈아 두는 오목. 저장된 판은 새 판에 밀린다.
    func startOmokLocal(names: [String]) {
        try? store.clear()
        savedRecord = nil
        let participants: [Participant] = names.map { .human(name: $0) }
        let record = MatchRecord(game: Omok.id, mode: .passAndPlay(names: names), participants: participants,
                                 moveLog: (try? MoveLog<Omok>.awaitingOpening().encoded()) ?? Data())
        if !launchOmok(record, transport: nil) { discardSavedGame() }
    }

    /// 컴퓨터와 겨루는 오목. 선공은 가위바위보로 정한다.
    func startOmokBot(_ difficulty: BotDifficulty) {
        startComputerGame(Omok.self, difficulty: difficulty) { launchOmok($0, transport: nil) }
    }

    /// UI 시험용 컴퓨터 오목(보통). 내가 흑으로 (0…3, 0)에 넷을 두어 (4, 0) 하나로 이긴다.
    private func startOmokNearWin() {
        var log = MoveLog<Omok>(opening: .init(firstSeat: 0, seed: 1))
        for x in 0..<4 { _ = log.append(.init(x: x, y: 0)); _ = log.append(.init(x: x, y: 18)) }
        let record = MatchRecord(game: Omok.id, mode: .versusBot(.normal), participants: [.human(name: "나"), .bot(.normal)],
                                 moveLog: (try? log.encoded()) ?? Data())
        beginComputerTicket(game: Omok.id, level: .normal)
        if !launchOmok(record, transport: nil) { discardSavedGame() }
    }

    // MARK: 섯다 컴퓨터 대전

    /// 섯다는 좌석 수가 바뀌고 상태를 저장하므로 다른 게임의 저장 칸과 따로 둔다.
    private let seotdaStore: SeotdaSaveStore

    /// 방의 컴퓨터 판은 대기실에 매인 판이라 메뉴의 이어 하기 칸과 따로 두고, 열 때마다 비운다.
    private let roomSeotdaStore = SeotdaSaveStore(defaults: UserDefaults(suiteName: "seotda.room") ?? .standard)

    /// 섯다·뱀주사위가 아닌 컴퓨터 판의 보상 표를 받는다. 표는 한 장뿐이므로 섯다·뱀주사위의 이어 할 경기를 함께 지운다.
    private func beginComputerTicket(game: String, level: BotDifficulty) {
        seotdaStore.clear()
        savedSeotda = nil
        snakesStore.clear()
        savedSnakes = nil
        ticketTask = Task { await wallet.beginComputerGame(game: game, level: level) }
    }

    /// 지금 받고 있는 컴퓨터 표. 판이 끝났을 때 이 일이 끝난 뒤에 표를 읽는다.
    @ObservationIgnored private var ticketTask: Task<Void, Never>?

    /// 저장된 섯다 경기. 메뉴의 이어 하기 카드에 쓰고, 저장이 바뀌는 곳(새 경기·이어 하기 실패·메뉴로 돌아옴)마다 다시 읽는다.
    private(set) var savedSeotda: SeotdaSave?

    private func reloadSavedSeotda() { savedSeotda = seotdaStore.load() }

    /// 컴퓨터 `computers`명(1–3, 모두 같은 단계)과 새 섯다 경기를 연다.
    func startSeotdaBot(computers: Int, level: BotDifficulty) {
        // 지갑의 컴퓨터 보상 표는 한 장뿐이므로 새 섯다 경기는 다른 게임의 이어 할 판도 지운다.
        seotdaStore.clear()
        savedSeotda = nil
        snakesStore.clear()
        savedSnakes = nil
        try? store.clear()
        savedRecord = nil
        let match = SeotdaLocalMatch(computers: Array(repeating: level, count: max(1, min(3, computers))),
                                     seed: UInt64.random(in: 1...UInt64.max), store: seotdaStore,
                                     rewards: WalletSeotdaRewards(wallet: wallet), hands: seotdaHands, openingTiming: openingTiming)
        countMissions(match)
        launchSeotda(match)
    }

    /// 메뉴에서 연 섯다 컴퓨터 판은 손마다 이룬 미션을 그 판의 표로 알린다(방의 컴퓨터 판에는 잇지 않는다).
    private func countMissions(_ match: SeotdaLocalMatch) {
        match.onMissions = { [weak self] ids in self?.achieveComputerMissions(ids, game: Seotda.id) }
    }

    /// 섯다 방에서 사람 하나와 컴퓨터(좌석마다의 단계)로 여는 기기 안 판. 보상이 없고 이어 하기로 남기지 않는다.
    func startRoomSeotdaBot(levels: [BotDifficulty]) {
        roomSeotdaStore.clear()
        let match = SeotdaLocalMatch(computers: Array(levels.prefix(3)), seed: UInt64.random(in: 1...UInt64.max),
                                     store: roomSeotdaStore, rewards: NoSeotdaRewards(), hands: seotdaHands,
                                     openingTiming: openingTiming)
        match.minimumClaimAge = 0
        launchSeotda(match)
    }

    /// 결과의 "한 판 더": 방에서 연 판이면 같은 컴퓨터로 방의 판을, 아니면 같은 수·단계로 메뉴의 새 경기를 연다.
    func seotdaAgain(levels: [BotDifficulty]) {
        if roomGame == .seotda, rooms.room != nil { startRoomSeotdaBot(levels: levels) }
        else { startSeotdaBot(computers: levels.count, level: levels.first ?? .normal) }
    }

    /// UI 시험이 컴퓨터 손을 정한다(`-openingComputerHand`). 정하지 않으면 무작위다.
    private var seotdaHands: (@Sendable (Int, Int) -> Hand)? {
        guard let hand = openingHand else { return nil }
        return { _, _ in hand }
    }

    func resumeSeotda() {
        guard let match = SeotdaLocalMatch(resume: seotdaStore, rewards: WalletSeotdaRewards(wallet: wallet)) else {
            seotdaStore.clear()
            savedSeotda = nil
            return
        }
        countMissions(match)
        launchSeotda(match)
    }

    private func launchSeotda(_ match: SeotdaLocalMatch) {
        openGame()
        if instantComputer { match.thinking = 0...0 }
        status = .playingSeotda(match)
        match.start()
    }

    // MARK: 뱀주사위 컴퓨터 대전

    /// 뱀주사위도 좌석 수가 바뀌고 상태를 저장하므로 다른 게임의 저장 칸과 따로 둔다.
    private let snakesStore: SnakesSaveStore
    /// UI 시험이 주사위 수열을 정한다(`-snakesSeed <n>`). 없으면 무작위다.
    private let snakesSeed: UInt64?

    /// 저장된 뱀주사위 경기. 메뉴의 이어 하기 카드에 쓴다.
    private(set) var savedSnakes: SnakesSave?

    /// 컴퓨터 `computers`명(1–3)과 고른 맵(무작위면 여기서 다섯 가운데 하나를 한 번 뽑는다)으로 새 뱀주사위 경기를 연다.
    func startSnakesBot(computers: Int, map: SnakesMapChoice) {
        // 지갑의 컴퓨터 보상 표는 한 장뿐이므로 새 뱀주사위 경기는 다른 게임의 이어 할 판도 지운다.
        snakesStore.clear()
        savedSnakes = nil
        seotdaStore.clear()
        savedSeotda = nil
        try? store.clear()
        savedRecord = nil
        let chosen: Snakes.MapID = switch map {
        case .map(let id): id
        case .random: Snakes.MapID.allCases.randomElement() ?? .gym
        }
        let match = SnakesLocalMatch(computers: computers, map: chosen, seed: snakesSeed ?? UInt64.random(in: 1...UInt64.max),
                                     store: snakesStore, rewards: WalletSnakesRewards(wallet: wallet), hands: seotdaHands,
                                     openingTiming: openingTiming)
        countMissions(match)
        launchSnakes(match)
    }

    /// 메뉴에서 연 뱀주사위 컴퓨터 판은 굴림마다 이룬 미션을 그 판의 표로 알린다(방의 컴퓨터 판에는 잇지 않는다).
    private func countMissions(_ match: SnakesLocalMatch) {
        match.onMissions = { [weak self] ids in self?.achieveComputerMissions(ids, game: Snakes.id) }
    }

    /// 결과의 "한 판 더": 같은 컴퓨터 수·같은 맵으로 새 경기를 연다.
    /// 결과의 "한 판 더": 방에서 연 판이면 같은 컴퓨터 수와 방의 맵(무작위면 다시 뽑는다)으로 방의 판을, 아니면 같은 컴퓨터 수·맵으로
    /// 메뉴의 새 경기를 연다.
    func snakesAgain() {
        guard case .playingSnakes(let match) = status else { return }
        if roomGame == .snakes, let room = rooms.room {
            let map: Snakes.MapID = switch room.snakesMap.flatMap(SnakesMapChoice.init(wire:)) {
            case .map(let id)?: id
            case .random?, nil: Snakes.MapID.allCases.randomElement() ?? match.map
            }
            startRoomSnakesBot(computers: match.computers, map: map)
        } else {
            startSnakesBot(computers: match.computers, map: .map(match.map))
        }
    }

    /// 방의 컴퓨터 판은 대기실에 매인 판이라 메뉴의 이어 하기 칸과 따로 두고, 열 때마다 비운다.
    private let roomSnakesStore = SnakesSaveStore(defaults: UserDefaults(suiteName: "snakes.room") ?? .standard)

    /// 뱀주사위 방에서 사람 하나와 컴퓨터로 여는 기기 안 판. 맵은 서버가 정했고(무작위면 서버가 뽑았다) 보상이 없으며 이어 하기로 남기지 않는다.
    func startRoomSnakesBot(computers: Int, map: Snakes.MapID) {
        roomSnakesStore.clear()
        let match = SnakesLocalMatch(computers: computers, map: map, seed: snakesSeed ?? UInt64.random(in: 1...UInt64.max),
                                     store: roomSnakesStore, rewards: NoSnakesRewards(), hands: seotdaHands, openingTiming: openingTiming)
        match.minimumClaimAge = 0
        launchSnakes(match)
    }

    func resumeSnakes() {
        guard let match = SnakesLocalMatch(resume: snakesStore, rewards: WalletSnakesRewards(wallet: wallet)) else {
            snakesStore.clear()
            savedSnakes = nil
            return
        }
        countMissions(match)
        launchSnakes(match)
    }

    private func launchSnakes(_ match: SnakesLocalMatch) {
        openGame()
        if instantComputer { match.rollDelay = 0...0 }
        status = .playingSnakes(match)
        match.start()
    }

    // MARK: 사과 게임

    /// 사과 게임 혼자 하기 최고 기록(기기에만 둔다).
    @ObservationIgnored let appleBestScores = AppleBestScores(defaults: .standard)

    /// 메뉴가 보이는 기본 판·기본 제한 시간의 혼자 하기 최고 기록. 없으면 nil이다.
    var appleSoloBest: Int? {
        appleBestScores.best(columns: AppleGame.defaultColumns, rows: AppleGame.defaultRows, seconds: AppleGame.defaultSeconds)
    }

    /// 혼자(`computers`가 비었으면) 또는 컴퓨터 1–3명과 새 사과 게임을 바로 시작한다. 이어 하기 저장은 없다.
    func startApple(computers: [BotDifficulty]) {
        launchApple(AppleLocalMatch(computers: computers))
    }

    /// 사과 판을 연다. 컴퓨터 대전은 다른 게임처럼 보상 표를 받고(컴퓨터는 모두 같은 단계라 첫 컴퓨터의 단계를 보내고 컴퓨터 수는
    /// 금액에 들지 않는다), 판이 끝나면 단독 1등일 때만 청구한다. 표는 한 장뿐이라 다른 게임의 이어 할 판을 지운다. 혼자 하기는 표를
    /// 만들지 않아 다른 게임의 이어 할 판을 그대로 두고, 끝난 판의 점수를 최고 기록에 남긴다.
    func launchApple(_ match: AppleLocalMatch) {
        openGame()
        if let level = match.levels.compactMap({ $0 }).first {
            try? store.clear()
            savedRecord = nil
            beginComputerTicket(game: AppleGame.id, level: level)
            match.onFinish = { [weak self, weak match] in
                guard let self, let match else { return }
                Task { await self.finishApple(match) }
            }
        } else {
            match.onFinish = { [weak self, weak match] in
                guard let self, let match else { return }
                self.recordAppleBest(match)
            }
        }
        status = .playingApple(match)
        match.start()
    }

    /// 끝난 혼자 하기 판의 점수를 그 판 크기·제한 시간의 최고 기록과 비교해 저장하고, 결과 화면이 읽을 기록을 판에 남긴다.
    private func recordAppleBest(_ match: AppleLocalMatch) {
        let board = match.boards[0]
        match.bestRecord = appleBestScores.record(board.score, columns: board.columns, rows: board.rows, seconds: Int(match.seconds))
    }

    /// 끝난 사과 컴퓨터 대전을 지갑에 알린다. 표 요청이 끝난 뒤, 컴퓨터 보상 청구가 표를 지우기 전에 그 판이 이룬 미션의 근거로 잡는다.
    private func finishApple(_ match: AppleLocalMatch) async {
        await ticketTask?.value
        achieveComputerMissions(MissionReport.apple(match), game: AppleGame.id)
        await wallet.finishComputerGame(won: match.wonAlone)
    }

    /// 결과의 "다시 하기": 같은 컴퓨터로 새 판을 연다.
    func appleAgain() {
        guard case .playingApple(let match) = status else { return }
        startApple(computers: match.levels.compactMap { $0 })
    }

    /// 맞고 컴퓨터 대전 새 판. 같은 기기에서 두 사람이 하는 모드는 없다(손패를 숨겨야 한다).
    func startMatgoBot(_ difficulty: BotDifficulty) {
        startComputerGame(Matgo.self, difficulty: difficulty) { launchMatgo($0) }
    }

    /// 기록을 읽어 맞고 컴퓨터 판을 연다. 온라인 맞고(서버가 패를 쥐는 판)는 19b에서 따로 연다.
    @discardableResult
    private func launchMatgo(_ record: MatchRecord) -> Bool {
        guard let log = readMoveLog(record, game: Matgo.self) else { return false }
        guard record.participants.count == Matgo.seatCount else {
            onlineError = "맞고 기록의 자리 수가 맞지 않다"
            return false
        }
        let match = OnlineMatch(game: Matgo.self, mode: record.mode, participants: record.participants, log: log, transport: nil,
                                computer: computer(for: record.participants) { state, level in
                                    var random = SystemRandomNumberGenerator()
                                    return MatgoBot.move(for: state, level: level, using: &random)
                                }, openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                substitute: { state in
                                    var random = SystemRandomNumberGenerator()
                                    return MatgoBot.move(for: state, level: .easy, using: &random)
                                })
        match.onFinished = { [weak self, weak match] in
            Task { await self?.records.reload() }
            if let match { Task { await self?.trackMoney(match) } }
        }
        if !log.isFinished { try? store.save(record) }
        let store = store
        var saved = record
        match.onLogChanged = { data in
            if let data { saved.moveLog = data; try? store.save(saved) } else { try? store.clear() }
        }
        openGame()
        status = .playingMatgo(match)
        match.startComputer()
        return true
    }

    /// 컴퓨터 대전 새 판. 저장된 판은 새 판에 밀린다. 사람이 좌석 0, 컴퓨터가 좌석 1이다.
    private func startComputerGame<G: Game>(_ game: G.Type, difficulty: BotDifficulty, launch: (MatchRecord) -> Bool) {
        try? store.clear()
        savedRecord = nil
        let record = MatchRecord(game: G.id, mode: .versusBot(difficulty), participants: [.human(name: "나"), .bot(difficulty)],
                                 moveLog: (try? MoveLog<G>.awaitingOpening().encoded()) ?? Data())
        // 대기실의 컴퓨터 판은 보상이 없으므로 앞선 컴퓨터 대전의 보상을 결과에 남기지 않는다.
        if roomGame == nil { beginComputerTicket(game: G.id, level: difficulty) } else { wallet.forgetLastReward() }
        if !launch(record) { discardSavedGame() }
    }

    /// 참가자에 컴퓨터가 있으면 그 좌석과 단계로 판 세션의 컴퓨터를 만든다. `pause`는 판에 따라 더 쉬는 초다.
    private func computer<G: Game>(for participants: [Participant],
                                   pause: @escaping @Sendable (G.State) -> Double = { _ in 0 },
                                   choose: @escaping @Sendable (G.State, BotLevel) -> G.Move) -> OnlineMatch<G>.Computer? {
        guard let seat = participants.firstIndex(where: { if case .bot = $0 { true } else { false } }),
              case .bot(let difficulty) = participants[seat], let level = BotLevel(rawValue: difficulty.rawValue) else { return nil }
        let instant = instantComputer
        return .init(seat: seat, thinking: instant ? 0...0 : 0.6...1.2, pause: { instant ? 0 : pause($0) }) { state in choose(state, level) }
    }

    /// 기록을 읽어 오목 판을 연다. 규칙에 어긋나는 로그면 열지 않고 이유를 남긴 채 거짓이다.
    @discardableResult
    private func launchOmok(_ record: MatchRecord, transport: (any TurnTransport)?, spectating: Bool = false,
                               stake: Int? = nil, balances: SeatMoney? = nil) -> Bool {
        guard let log = readMoveLog(record, game: Omok.self) else { return false }
        // 좌석 수가 어긋난 기록은 `OnlineMatch`의 precondition에 걸려 앱이 죽는다. 여기서 돌려보낸다.
        guard record.participants.count == Omok.seatCount else {
            onlineError = "오목 기록의 자리 수가 맞지 않다"
            return false
        }
        let match = OnlineMatch(game: Omok.self, mode: record.mode, participants: record.participants, log: log, transport: transport,
                                computer: computer(for: record.participants) { state, level in
                                    var random = SystemRandomNumberGenerator()
                                    return OmokBot.move(for: state, level: level, using: &random)
                                }, openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                substitute: { state in
                                    var random = SystemRandomNumberGenerator()
                                    return OmokBot.move(for: state, level: .easy, using: &random)
                                }, spectating: spectating, stake: stake, balances: balances)
        match.onFinished = { [weak self, weak match] in
            Task { await self?.records.reload() }
            if let match { Task { await self?.trackMoney(match) } }
        }
        if transport == nil {
            if !log.isFinished { try? store.save(record) }
            let store = store
            var saved = record
            match.onLogChanged = { data in
                if let data { saved.moveLog = data; try? store.save(saved) } else { try? store.clear() }
            }
        } else {
            match.startListening()
        }
        openGame()
        status = .playingOmok(match)
        match.startComputer()
        return true
    }

    /// 한 기기에서 번갈아 던지는 컵퐁. 저장된 판은 새 판에 밀린다.
    func startCupPongLocal(names: [String]) {
        try? store.clear()
        savedRecord = nil
        let participants: [Participant] = names.map { .human(name: $0) }
        let record = MatchRecord(game: CupPong.id, mode: .passAndPlay(names: names), participants: participants,
                                 moveLog: (try? MoveLog<CupPong>.awaitingOpening().encoded()) ?? Data())
        if !launchCupPong(record, transport: nil) { discardSavedGame() }
    }

    /// 컴퓨터와 겨루는 컵퐁. 내가 먼저 던진다.
    func startCupPongBot(_ difficulty: BotDifficulty) {
        startComputerGame(CupPong.self, difficulty: difficulty) { launchCupPong($0, transport: nil) }
    }

    /// 기록을 읽어 컵퐁 판을 연다. 규칙에 어긋나는 로그면 열지 않고 이유를 남긴 채 거짓이다.
    @discardableResult
    private func launchCupPong(_ record: MatchRecord, transport: (any TurnTransport)?, stake: Int? = nil,
                               balances: SeatMoney? = nil) -> Bool {
        guard let log = readMoveLog(record, game: CupPong.self) else { return false }
        // 좌석 수가 어긋난 기록은 `OnlineMatch`의 precondition에 걸려 앱이 죽는다. 여기서 돌려보낸다.
        guard record.participants.count == CupPong.seatCount else {
            onlineError = "컵퐁 기록의 자리 수가 맞지 않다"
            return false
        }
        let match = OnlineMatch(game: CupPong.self, mode: record.mode, participants: record.participants, log: log, transport: transport,
                                computer: computer(for: record.participants) { state, level in
                                    var random = SystemRandomNumberGenerator()
                                    return CupPongBot.shot(for: state, level: level, using: &random)
                                }, openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                substitute: { state in
                                    var random = SystemRandomNumberGenerator()
                                    return CupPongBot.shot(for: state, level: .easy, using: &random)
                                }, stake: stake, balances: balances)
        match.onFinished = { [weak self, weak match] in
            Task { await self?.records.reload() }
            if let match { Task { await self?.trackMoney(match) } }
        }
        if transport == nil {
            if !log.isFinished { try? store.save(record) }
            let store = store
            var saved = record
            match.onLogChanged = { data in
                if let data { saved.moveLog = data; try? store.save(saved) } else { try? store.clear() }
            }
        } else {
            match.startListening()
        }
        openGame()
        status = .playingCupPong(match)
        match.startComputer()
        return true
    }

    /// 여는 수에 씨앗과 선공을 담아 첫 발 전에도 같은 판을 복원한다.
    private func newArcheryLog() -> MoveLog<Archery> {
        MoveLog<Archery>.awaitingOpening()
    }

    func startArcheryLocal(names: [String], venue: String? = nil) {
        try? store.clear()
        savedRecord = nil
        var record = MatchRecord(game: Archery.id, mode: .passAndPlay(names: names),
                                 participants: names.map { .human(name: $0) },
                                 moveLog: (try? newArcheryLog().encoded()) ?? Data())
        record.archeryVenue = venue ?? UserDefaults.standard.string(forKey: "archery.venue") ?? "random"
        if !launchArchery(record, transport: nil) { discardSavedGame() }
    }

    func startArcheryBot(_ difficulty: BotDifficulty, venue: String? = nil) {
        try? store.clear()
        savedRecord = nil
        var record = MatchRecord(game: Archery.id, mode: .versusBot(difficulty),
                                 participants: [.human(name: "나"), .bot(difficulty)],
                                 moveLog: (try? newArcheryLog().encoded()) ?? Data())
        if roomGame == nil { beginComputerTicket(game: Archery.id, level: difficulty) }
        record.archeryVenue = venue ?? UserDefaults.standard.string(forKey: "archery.venue") ?? "random"
        if !launchArchery(record, transport: nil) { discardSavedGame() }
    }

    /// 다음 판은 방금 경기의 실제 사로를 유지한다.
    func archeryAgain() {
        guard case .playingArchery(let match) = status else { return }
        let venue = ArcheryVenue.resolve(seed: match.state.seed ?? 0, selected: match.archeryVenue).rawValue
        switch match.mode {
        case .versusBot(let difficulty): startArcheryBot(difficulty, venue: venue)
        case .passAndPlay(let names): startArcheryLocal(names: names, venue: venue)
        default: returnToMenu()
        }
    }

    /// 기록을 읽어 활쏘기 판을 연다. 규칙에 어긋나는 로그면 열지 않고 이유를 남긴 채 거짓이다.
    @discardableResult
    private func launchArchery(_ record: MatchRecord, transport: (any TurnTransport)?, spectating: Bool = false,
                               stake: Int? = nil, balances: SeatMoney? = nil) -> Bool {
        guard let log = readMoveLog(record, game: Archery.self), (log.needsOpening || log.state.seed != nil) else { return false }
        // 좌석 수가 어긋난 기록은 `OnlineMatch`의 precondition에 걸려 앱이 죽는다. 여기서 돌려보낸다.
        guard record.participants.count == Archery.seatCount else {
            onlineError = "활쏘기 기록의 자리 수가 맞지 않다"
            return false
        }
        let match = OnlineMatch(game: Archery.self, mode: record.mode, participants: record.participants, log: log, transport: transport,
                                computer: computer(for: record.participants) { state, level in
                                    var random = SystemRandomNumberGenerator()
                                    return ArcheryBot.move(for: state, level: level, using: &random)
                                }, openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                substitute: { state in
                                    var random = SystemRandomNumberGenerator()
                                    return ArcheryBot.move(for: state, level: .easy, using: &random)
                                }, spectating: spectating, stake: stake, balances: balances)
        match.archeryVenue = record.archeryVenue
        match.onFinished = { [weak self, weak match] in
            Task { await self?.records.reload() }
            if let match { Task { await self?.trackMoney(match) } }
        }
        if transport == nil {
            if !log.isFinished { try? store.save(record) }
            let store = store
            var saved = record
            match.onLogChanged = { data in
                if let data { saved.moveLog = data; try? store.save(saved) } else { try? store.clear() }
            }
        } else {
            match.startListening()
        }
        openGame()
        status = .playingArchery(match)
        match.startComputer()
        return true
    }

    /// 한 기기에서 번갈아 튕기는 알까기. 저장된 판은 새 판에 밀린다.
    func startAlkkagiLocal(names: [String]) {
        try? store.clear()
        savedRecord = nil
        let participants: [Participant] = names.map { .human(name: $0) }
        let record = MatchRecord(game: Alkkagi.id, mode: .passAndPlay(names: names), participants: participants,
                                 moveLog: (try? MoveLog<Alkkagi>.awaitingOpening().encoded()) ?? Data())
        if !launchAlkkagi(record, transport: nil) { discardSavedGame() }
    }

    /// 컴퓨터와 겨루는 알까기. 1라운드 선공은 가위바위보로 정한다.
    func startAlkkagiBot(_ difficulty: BotDifficulty) {
        startComputerGame(Alkkagi.self, difficulty: difficulty) { launchAlkkagi($0, transport: nil) }
    }

    /// 기록을 읽어 알까기 판을 연다. 규칙에 어긋나는 로그면 열지 않고 이유를 남긴 채 거짓이다.
    @discardableResult
    private func launchAlkkagi(_ record: MatchRecord, transport: (any TurnTransport)?, spectating: Bool = false,
                               stake: Int? = nil, balances: SeatMoney? = nil) -> Bool {
        guard let log = readMoveLog(record, game: Alkkagi.self) else { return false }
        // 좌석 수가 어긋난 기록은 `OnlineMatch`의 precondition에 걸려 앱이 죽는다. 여기서 돌려보낸다.
        guard record.participants.count == Alkkagi.seatCount else {
            onlineError = "알까기 기록의 자리 수가 맞지 않다"
            return false
        }
        let match = OnlineMatch(game: Alkkagi.self, mode: record.mode, participants: record.participants, log: log, transport: transport,
                                // 라운드 결과 카드를 읽을 틈을 두고 다음 라운드를 연다.
                                computer: computer(for: record.participants, pause: { $0.phase == .roundOver ? 2.5 : 0 }) { state, level in
                                    var random = SystemRandomNumberGenerator()
                                    return AlkkagiBot.move(for: state, level: level, using: &random)
                                }, openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                substitute: { state in
                                    var random = SystemRandomNumberGenerator()
                                    return AlkkagiBot.move(for: state, level: .easy, using: &random)
                                }, spectating: spectating, stake: stake, balances: balances)
        match.onFinished = { [weak self, weak match] in
            Task { await self?.records.reload() }
            if let match { Task { await self?.trackMoney(match) } }
        }
        if transport == nil {
            if !log.isFinished { try? store.save(record) }
            let store = store
            var saved = record
            match.onLogChanged = { data in
                if let data { saved.moveLog = data; try? store.save(saved) } else { try? store.clear() }
            }
        } else {
            match.startListening()
        }
        openGame()
        status = .playingAlkkagi(match)
        match.startComputer()
        return true
    }

    /// 그 판의 좌석 보유금 저장소. 서버 판(대진 판 포함)을 열 때마다 새로 만들고 판 세션이 읽기를 맡는다.
    func balances(for match: UUID) -> SeatMoney { SeatMoney(matchID: match, backend: seatMoneyBackend) }

    /// Supabase 행으로 게임을 연다. 게스트가 아직 없는 대기 방은 열지 않는다. `spectating`이면 토너먼트에서 떨어진 사람이
    /// 남의 대진 판을 받기만 하는 전송으로 연다.
    @discardableResult
    func openSupabaseMatch(_ row: MatchRow, spectating: Bool = false) -> Bool {
        guard let uid = supabase.uid else {
            onlineError = "로그인되지 않았다"
            return false
        }
        return openSupabaseMatch(row, localUid: uid,
                                 transport: SupabaseTurnTransport(client: supabase.client, matchID: row.id, initialOpening: row.opening,
                                    initialClock: row.clock.map { ClockUpdate(clock: $0, status: row.status, winnerSeat: row.winnerSeat,
                                        serverNow: nil, eventCount: row.eventCount, revision: row.updatedAt,
                                        endReason: row.endReason.flatMap(MatchClock.Reason.init(rawValue:))) },
                                    groupMatch: row.seatCount > 2, spectating: spectating),
                                 spectating: spectating)
    }

    /// 테스트가 전송을 바꿔 끼울 수 있는 핵심. 대기실에서 열린 판이면 끝나거나 메뉴로 나갈 때 같은 대기실로 돌아가게 한다.
    /// 방장의 시작, 손님의 따라 열기, 푸시, 이어하기가 모두 이 길을 지난다.
    @discardableResult
    func openSupabaseMatch(_ row: MatchRow, localUid: UUID, transport: any TurnTransport, spectating: Bool = false) -> Bool {
        guard launchSupabaseMatch(row, localUid: localUid, transport: transport, spectating: spectating) else { return false }
        if let roomID = row.roomId, let game = GameID(rawValue: row.game) {
            roomGame = game
            if rooms.room?.id != roomID { Task { await rooms.resume(roomID) } }
        } else {
            roomGame = nil
        }
        // 대진 판이면 그 토너먼트를 따라간다. 알림·이어하기로 연 판은 세션이 없으니 추첨 없이 붙인다.
        if let id = row.tournamentId, let game = GameID(rawValue: row.game) {
            tournamentMatchID = row.id
            let attached = tournament?.id == id
            attachTournament(id, game: game, localUid: localUid, initial: nil, showDraw: false)
            if !attached { Task { [tournament] in await tournament?.refresh() } }
        } else {
            tournamentMatchID = nil
        }
        return true
    }

    /// 관전자의 좌석. 두 대국자 모두 원격이고, 컴퓨터 좌석은 "bot-<좌석>"이라는 이름 없는 원격이다(컴퓨터 수는 대국자 기기가 올린다).
    private func spectatorParticipants(_ row: MatchRow, localUid: UUID) -> [Participant] {
        row.seats(localUid: localUid).enumerated().map { seat, player in
            .remote(playerID: player.id ?? "bot-\(seat)", name: player.name ?? "컴퓨터")
        }
    }

    /// 대국자면 내 좌석이 있어야 하고, 관전자면 자리 없이 모두 원격이다.
    private func boardParticipants(_ row: MatchRow, localUid: UUID, spectating: Bool) -> [Participant]? {
        if spectating { return spectatorParticipants(row, localUid: localUid) }
        let participants = seatParticipants(localID: localUid.uuidString, players: row.seats(localUid: localUid))
        guard participants.contains(where: \.isHuman) else { onlineError = "이 매치에 내 자리가 없습니다"; return nil }
        return participants
    }

    /// `row.game`으로 요트와 오목을 가른다.
    private func launchSupabaseMatch(_ row: MatchRow, localUid: UUID, transport: any TurnTransport, spectating: Bool = false) -> Bool {
        // 3–4좌석 판은 손님 칸이 늘 비어 있고 좌석은 seat_uids·seats에 있다. 토너먼트의 컴퓨터 좌석 판은 손님 칸 대신 단계가 있다.
        guard row.guestUid != nil || row.guestBot != nil || row.seatCount > 2 else { onlineError = "상대가 아직 들어오지 않았다"; return false }
        // 관전은 토너먼트가 있는 활쏘기·오목·알까기만이다.
        if spectating, ![GameID.omok, .archery, .alkkagi].contains(GameID(rawValue: row.game)) {
            onlineError = "관전할 수 없는 게임이다"; return false
        }
        switch GameID(rawValue: row.game) {
        case .yacht:
            let group = row.seatCount > 2
            return openOnlineMatch(matchID: row.id.uuidString, localID: localUid.uuidString,
                                   players: row.seats(localUid: localUid), matchData: row.log, transport: transport,
                                   groupSeats: group ? row.groupSeats : [], groupOpening: group ? row.opening : nil, stake: row.stake,
                                   balances: balances(for: row.id))
        case .omok:
            if case .playingOmok(let match) = status, match.mode == .online(matchID: row.id.uuidString), match.isSpectating == spectating { return true }
            guard let participants = boardParticipants(row, localUid: localUid, spectating: spectating) else { return false }
            onlineError = nil
            return launchOmok(MatchRecord(game: Omok.id, mode: .online(matchID: row.id.uuidString),
                                          participants: participants, moveLog: row.log),
                              transport: transport, spectating: spectating, stake: row.stake, balances: balances(for: row.id))
        case .cuppong:
            if case .playingCupPong(let match) = status, match.mode == .online(matchID: row.id.uuidString) { return true }
            let participants = seatParticipants(localID: localUid.uuidString, players: row.seats(localUid: localUid))
            guard participants.contains(where: \.isHuman) else { onlineError = "이 매치에 내 자리가 없습니다"; return false }
            onlineError = nil
            return launchCupPong(MatchRecord(game: CupPong.id, mode: .online(matchID: row.id.uuidString),
                                             participants: participants, moveLog: row.log),
                                 transport: transport, stake: row.stake, balances: balances(for: row.id))
        case .archery:
            if case .playingArchery(let match) = status, match.mode == .online(matchID: row.id.uuidString), match.isSpectating == spectating { return true }
            guard let participants = boardParticipants(row, localUid: localUid, spectating: spectating) else { return false }
            onlineError = nil
            var record = MatchRecord(game: Archery.id, mode: .online(matchID: row.id.uuidString),
                                     participants: participants, moveLog: row.log)
            record.archeryVenue = row.archeryVenue
            return launchArchery(record,
                                 transport: transport, spectating: spectating, stake: row.stake, balances: balances(for: row.id))
        case .alkkagi:
            if case .playingAlkkagi(let match) = status, match.mode == .online(matchID: row.id.uuidString), match.isSpectating == spectating { return true }
            guard let participants = boardParticipants(row, localUid: localUid, spectating: spectating) else { return false }
            onlineError = nil
            return launchAlkkagi(MatchRecord(game: Alkkagi.id, mode: .online(matchID: row.id.uuidString),
                                             participants: participants, moveLog: row.log),
                                 transport: transport, spectating: spectating, stake: row.stake, balances: balances(for: row.id))
        case .matgo:
            if case .playingMatgoOnline(let match) = status, match.matchID == row.id { return true }
            guard !spectating, let seat = row.seat(of: localUid) else { onlineError = "이 매치에 내 자리가 없습니다"; return false }
            onlineError = nil
            let players = row.seats(localUid: localUid).enumerated().map { index, player in
                // 보유금은 두 좌석 모두 서버에서 읽은 값(쓸 수 있는 돈 + 묶인 돈)으로 채운다.
                MatgoSession.Seat(name: player.name ?? "상대", avatarStyle: index, money: nil)
            }
            // 선이 정해지는 순간 서버가 나눠 log.matgo를 쓰므로, 그것이 없으면 아직 가위바위보 중이다.
            let decoded = try? JSONSerialization.jsonObject(with: row.log) as? [String: Any]
            launchMatgoOnline(MatgoOnlineMatch(matchID: row.id, mySeat: seat, players: players, pointValue: row.stake ?? 0,
                                               needsOpening: decoded?["matgo"] == nil, transport: transport,
                                               backend: SupabaseMatgoBackend(client: supabase.client), openingTiming: openingTiming,
                                               balances: balances(for: row.id)))
            return true
        case .seotda:
            if case .playingSeotdaOnline(let match) = status, match.matchID == row.id { return true }
            guard !spectating, let seat = row.seat(of: localUid) else { onlineError = "이 매치에 내 자리가 없습니다"; return false }
            onlineError = nil
            let players = row.seats(localUid: localUid).enumerated().map { index, player in
                SeotdaSession.Seat(name: player.name ?? (player.bot != nil ? "컴퓨터" : "상대"), avatarStyle: index, isComputer: player.bot != nil)
            }
            // 선이 정해지는 순간 서버가 나눠 log.seotda를 쓰므로, 그것이 없으면 아직 가위바위보 중이다.
            let decoded = try? JSONSerialization.jsonObject(with: row.log) as? [String: Any]
            launchSeotdaOnline(SeotdaOnlineMatch(matchID: row.id, mySeat: seat, players: players, stake: row.stake ?? 0, held: 0,
                                                 transport: transport, backend: SupabaseSeotdaBackend(client: supabase.client),
                                                 groupSeats: row.seatCount > 2 ? row.groupSeats : nil, needsOpening: decoded?["seotda"] == nil,
                                                 groupOpening: row.seatCount > 2 ? row.opening : nil, openingTiming: openingTiming,
                                                 balances: balances(for: row.id)))
            return true
        case .snakes:
            if case .playingSnakesOnline(let match) = status, match.matchID == row.id { return true }
            guard !spectating, let seat = row.seat(of: localUid) else { onlineError = "이 매치에 내 자리가 없습니다"; return false }
            onlineError = nil
            let seats = row.seats(localUid: localUid)
            let computers = seats.filter { $0.bot != nil }.count
            var number = 0
            let players = seats.map { player -> SnakesSession.Seat in
                guard player.bot != nil else { return .init(name: player.name ?? "상대", isComputer: false) }
                number += 1
                return .init(name: computers == 1 ? "컴퓨터" : "컴퓨터 \(number)", isComputer: true)
            }
            // 선이 정해지는 순간 서버가 판을 열어 log.snakes를 쓰므로, 그것이 없으면 아직 가위바위보 중이다.
            let decoded = try? JSONSerialization.jsonObject(with: row.log) as? [String: Any]
            launchSnakesOnline(SnakesOnlineMatch(matchID: row.id, mySeat: seat, players: players, stake: row.stake ?? 0,
                                                 transport: transport, backend: SupabaseSnakesBackend(client: supabase.client),
                                                 groupSeats: row.seatCount > 2 ? row.groupSeats : nil, needsOpening: decoded?["snakes"] == nil,
                                                 groupOpening: row.seatCount > 2 ? row.opening : nil, openingTiming: openingTiming,
                                                 balances: balances(for: row.id)))
            return true
        case .apple:
            if case .playingAppleOnline(let match) = status, match.matchID == row.id { return true }
            guard !spectating, let seat = row.seat(of: localUid) else { onlineError = "이 매치에 내 자리가 없습니다"; return false }
            onlineError = nil
            let players = row.seats(localUid: localUid)
            launchAppleOnline(AppleOnlineMatch(matchID: row.id, mySeat: seat, names: players.map { $0.name ?? "상대" },
                                               uids: players.map { $0.id.flatMap(UUID.init(uuidString:)) },
                                               stake: row.stake ?? 0, transport: transport,
                                               backend: SupabaseAppleBackend(client: supabase.client)))
            return true
        default:
            onlineError = "아직 지원하지 않는 게임이다: \(row.game)"
            return false
        }
    }

    /// 온라인 뱀주사위 판을 연다. 끝나거나 내가 나가면 서버가 정산한 손익을 읽어 결과에 넣는다.
    func launchSnakesOnline(_ match: SnakesOnlineMatch) {
        match.onMissions = { [weak self, weak match] ids in
            if let match { self?.missions.achieve(ids, evidence: .match(match.matchID)) }
        }
        match.onFinished = { [weak self, weak match] in
            guard let self, let match else { return }
            Task {
                await self.records.reload()
                await self.wallet.track(match: match.matchID, outcome: .unfinished, serverEnded: true)
                if let money = self.wallet.money(for: match.matchID), money.state != .pending { match.settledNet = money.amount }
            }
        }
        openGame()
        status = .playingSnakesOnline(match)
        match.start()
    }

    /// 온라인 사과 판을 연다. 끝나거나 내가 시작 뒤에 나가면 이룬 미션을 그 판을 근거로 청구하고, 지갑이 정산될 때까지 판 돈을 읽어
    /// 정산된 돈만 결과에 넣는다(그 전의 결과는 "결과를 확인하고 있다"다).
    func launchAppleOnline(_ match: AppleOnlineMatch) {
        match.onFinished = { [weak self, weak match] in
            guard let self, let match else { return }
            self.missions.achieve(MissionReport.apple(match), evidence: .match(match.matchID))
            Task {
                await self.records.reload()
                await self.wallet.track(match: match.matchID, outcome: .unfinished, serverEnded: true)
                if let money = self.wallet.money(for: match.matchID), money.state != .pending { match.money = money }
            }
        }
        openGame()
        status = .playingAppleOnline(match)
        match.start()
    }

    /// 온라인 섯다 판을 연다. 끝나거나 내가 일어나면 서버가 정산한 손익을 읽어 결과에 넣는다.
    func launchSeotdaOnline(_ match: SeotdaOnlineMatch) {
        match.onMissions = { [weak self, weak match] ids in
            if let match { self?.missions.achieve(ids, evidence: .match(match.matchID)) }
        }
        match.onFinished = { [weak self, weak match] in
            guard let self, let match else { return }
            Task {
                await self.records.reload()
                await self.wallet.track(match: match.matchID, outcome: .unfinished, serverEnded: true)
                if let money = self.wallet.money(for: match.matchID), money.state != .pending { match.settledNet = money.amount }
            }
        }
        openGame()
        status = .playingSeotdaOnline(match)
        match.start()
    }

    /// 온라인 맞고 판을 연다. 끝나면 서버가 곧바로 정산한 돈을 읽어 결과에 넣는다.
    func launchMatgoOnline(_ match: MatgoOnlineMatch) {
        match.onMissions = { [weak self, weak match] ids in
            if let match { self?.missions.achieve(ids, evidence: .match(match.matchID)) }
        }
        match.onFinished = { [weak self, weak match] in
            guard let self, let match else { return }
            Task {
                await self.records.reload()
                let outcome: LocalOutcome = match.view?.result.map { .win(seat: $0.winner) }
                    ?? match.serverEnd?.winnerSeat.map { .win(seat: $0) } ?? .unfinished
                await self.wallet.track(match: match.matchID, outcome: outcome, serverEnded: true)
                if let money = self.wallet.money(for: match.matchID), money.state == .settled { match.settledMoney = money.amount }
            }
        }
        openGame()
        status = .playingMatgoOnline(match)
        match.start()
    }

    private func readMoveLog<G: Game>(_ record: MatchRecord, game: G.Type) -> MoveLog<G>? {
        guard let data = record.moveLog else {
            onlineError = "\(G.displayName) 기록을 읽을 수 없습니다."
            return nil
        }
        do {
            return try MoveLog<G>.decoded(from: data)
        } catch let error as RulesVersionError {
            onlineError = error.localizedDescription
        } catch {
            onlineError = "\(G.displayName) 기록을 읽을 수 없습니다."
        }
        return nil
    }

    /// GameKit 객체 없이 테스트할 수 있는 핵심. 성공하면 참.
    ///
    /// 이미 같은 매치를 플레이 중이면(알림으로 앱이 다시 열린 경우) 세션을 새로 만들지 않는다 —
    /// 새 로그는 transport 스트림으로 들어오고 있는 세션이 재생한다.
    @discardableResult
    func openOnlineMatch(matchID: String, localID: String, players: [SeatPlayer],
                         matchData: Data?, transport: any TurnTransport,
                         groupSeats: [GroupSeat] = [], groupOpening: OpeningStatus? = nil, stake: Int? = nil,
                         balances: SeatMoney? = nil) -> Bool {
        if case .playing(let session) = status, session.record.mode == .online(matchID: matchID) {
            return true
        }
        let participants = seatParticipants(localID: localID, players: players)
        guard participants.contains(where: \.isHuman) else {
            onlineError = "이 매치에 내 자리가 없습니다"
            return false
        }
        let log: MatchLog
        if let data = matchData, !data.isEmpty {
            guard let decoded = try? MatchLog.decoded(from: data), decoded.playerCount == participants.count else {
                onlineError = "매치 데이터를 읽을 수 없습니다"
                return false
            }
            log = decoded
        } else {
            log = MatchLog(playerCount: participants.count)
        }
        onlineError = nil
        let record = MatchRecord(mode: .online(matchID: matchID), participants: participants, log: log)
        launch(record, transport: transport, groupSeats: groupSeats, groupOpening: groupOpening, stake: stake, balances: balances)
        return true
    }

    private func launch(_ record: MatchRecord, transport: (any TurnTransport)? = nil,
                        groupSeats: [GroupSeat] = [], groupOpening: OpeningStatus? = nil, stake: Int? = nil,
                        balances: SeatMoney? = nil) {
        guard let stage else { return }
        stage.reset()
        let session = GameSession(driver: LocalDriver(), stage: stage, record: record, transport: transport,
                                  openingTiming: openingTiming, forcedHand: openingHand, forcedChoice: openingChoice,
                                  groupSeats: groupSeats, groupOpening: groupOpening, stake: stake, balances: balances)
        session.onFinished = { [weak self, weak session] in
            Task { await self?.records.reload() }
            if let session { Task { await self?.trackMoney(session) } }
        }
        if transport == nil {
            if !record.log.isFinished { try? store.save(record) }
            let store = store
            session.onLogChanged = { record in try? store.save(record) }
        } else {
            session.startListening()
        }

        // 복원한 판이면 주사위를 마지막 상태로 앉힌다. 그림은 즉시 확정되지만
        // roll()이 async라 한 틱 뒤에 실행된다 — 첫 입력보다는 항상 먼저다.
        let state = record.log.state
        if state.phase == .rolling {
            Task { @MainActor in
                _ = await stage.roll(values: state.dice, slots: Array(0..<YachtCore.diceCount),
                                     direction: .center, skipAnimation: true)
                stage.placeHeld(state.held.sorted(), values: state.dice)
                session.resumeTurnOwner()
            }
        } else {
            session.resumeTurnOwner()
        }
        openGame()
        status = .playing(session)
    }

    /// 지금 열려 있는 판의 수신·재생 루프를 접는다. 화면을 떠난 세션이 계속 서버를 듣고 있으면
    /// 새 판과 함께 두 세션이 같은 매치를 재생하고, 봇은 보이지 않는 곳에서 턴을 이어 둔다.
    private func stopCurrentGame() {
        switch status {
        case .playing(let session): session.stop()
        case .playingOmok(let match): match.stop()
        case .playingCupPong(let match): match.stop()
        case .playingAlkkagi(let match): match.stop()
        case .playingArchery(let match): match.stop()
        case .playingMatgo(let match): match.stop()
        case .playingMatgoOnline(let match): match.stop()
        case .playingSeotda(let match): match.stop()
        case .playingSeotdaOnline(let match): match.stop()
        case .playingSnakesOnline(let match): match.stop()
        case .playingSnakes(let match): match.stop()
        case .playingApple(let match): match.stop()
        case .playingAppleOnline(let match): match.stop()
        default: break
        }
    }
}
