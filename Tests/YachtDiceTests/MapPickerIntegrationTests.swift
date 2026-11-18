import Foundation
import Testing
import GameCore
@testable import YachtDice

@MainActor @Suite(.serialized)
struct MapPickerIntegrationTests {
    @Test func 보상_표는_메뉴_사로를_방의_컴퓨터_경기는_방_사로를_쓴다() async throws {
        let old = UserDefaults.standard.object(forKey: "archery.venue")
        defer { UserDefaults.standard.set(old, forKey: "archery.venue") }
        UserDefaults.standard.set("snow", forKey: "archery.venue")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush", "-fakeLobby", "-fakeWallet"])
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        container.startArcheryBot(.easy)
        let deadline = ContinuousClock.now + .seconds(5)
        while container.wallet.computerTicket(game: "archery") == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(container.wallet.computerTicket(game: "archery") != nil)
        guard case .playingArchery(let menuMatch) = container.status else { Issue.record("메뉴 경기가 없다"); return }
        #expect(menuMatch.archeryVenue == "snow")
        container.returnToMenu()
        // 대기실 컴퓨터 경기는 메뉴 저장값이 아니라 방에서 고른 사로를 쓴다.
        UserDefaults.standard.set("forest", forKey: "archery.venue")
        try await container.rooms.create(game: .archery, title: "사로 검증", stake: 10000, password: nil, archeryVenue: "snow")
        try await container.rooms.addBot(level: "easy")
        try await container.startRoom()
        guard case .playingArchery(let roomMatch) = container.status else { Issue.record("방 경기가 없다"); return }
        #expect(roomMatch.archeryVenue == "snow")
        try await ArcheryAssets.prepare(venue: .snow)
        await ArcheryFieldTextures.prepare()
        #expect(ArcheryScene(venue: .snow).attachedVenue == .snow)
    }

    @Test func 미리읽기와_시작이_겹쳐도_요청한_자산을_붙인다() async throws {
        await ArcheryFieldTextures.prepare()
        for venue in ArcheryVenue.allCases {
            let preview = Task { try await ArcheryAssets.prepare(venue: .dusk) }
            try await ArcheryAssets.prepare(venue: venue)
            let scene = ArcheryScene(venue: venue)
            #expect(scene.attachedVenue == venue)
            try await preview.value
            #expect(scene.attachedVenue == venue)
        }
    }

    @Test func 무작위_저장의_부제는_실제로_정해진_사로다() throws {
        let log = MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 19))
        var record = MatchRecord(game: "archery", mode: .passAndPlay(names: ["가", "나"]),
                                 participants: [.human(name: "가"), .human(name: "나")], moveLog: try log.encoded())
        record.archeryVenue = "random"
        #expect(record.archerySubtitle.hasSuffix(" · 바닷가 절벽"))
        record.archeryVenue = "snow"
        #expect(record.archerySubtitle.hasSuffix(" · 눈 덮인 아침"))
    }
}
