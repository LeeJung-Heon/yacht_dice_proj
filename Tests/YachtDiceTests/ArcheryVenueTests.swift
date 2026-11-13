import Foundation
import Testing
import GameCore
import RealityKit
@testable import YachtDice

@Suite(.serialized)
struct ArcheryVenueTests {
    @Test func 씨앗은_고정된_사로로_고르게_나뉜다() {
        #expect((0..<8).map { ArcheryVenue.resolve(seed: UInt32($0)) } == [.dusk,.forest,.snow,.coast,.dusk,.forest,.snow,.coast])
        #expect(ArcheryVenue.resolve(seed: .max) == .coast)
        let counts = Dictionary(grouping: (0..<4096).map { ArcheryVenue.resolve(seed: UInt32($0)) }, by: { $0 })
        #expect(counts.values.allSatisfy { $0.count == 1024 })
    }

    @Test func 명시한_사로는_씨앗과_무관하다() {
        for venue in ArcheryVenue.allCases {
            #expect(ArcheryVenue.resolve(seed: 9, selected: venue.rawValue) == venue)
        }
        #expect(ArcheryVenue.resolve(seed: 9, selected: "random") == .forest)
    }
    @Test func 선택은_기록에_남고_예전_활쏘기_기록은_해질녘이다() throws {
        var record = MatchRecord(mode: .passAndPlay(names: ["가", "나"]))
        record.archeryVenue = "snow"
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(MatchRecord.self, from: data).archeryVenue == "snow")
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "archeryVenue")
        #expect(try JSONDecoder().decode(MatchRecord.self, from: JSONSerialization.data(withJSONObject: object)).archeryVenue == nil)
        object["game"] = "archery"
        #expect(try JSONDecoder().decode(MatchRecord.self, from: JSONSerialization.data(withJSONObject: object)).archeryVenue == "dusk")
    }

    @MainActor @Test func 사로를_교체하면_이전_원본을_놓는다() async throws {
        for venue in ArcheryVenue.allCases {
            try await ArcheryAssets.prepare(venue: venue)
            #expect(ArcheryAssets.retainedRanges == [venue.assetName])
            #expect(!ArcheryAssets.copy(venue.assetName).children.isEmpty)
            await ArcheryFieldTextures.prepare()
            let scene = ArcheryScene(venue: venue)
            #expect(SnakesAssetMetrics.measure(scene.root).textureBytes <= 24 * 1024 * 1024)
            if venue == .forest {
                let decor = try #require(scene.root.findEntity(named: "venue_backstop"))
                #expect(decor.parent?.name == "stand")
                for round in 1...3 {
                    scene.setRound(round)
                    #expect(abs(decor.position(relativeTo: scene.root).z + Float(Archery.distance(round: round)) / 1000) < 0.001)
                }
            }
            if venue == .coast {
                let bunting = try #require(scene.root.findEntity(named: "bunting.0"))
                scene.setWind(.init(x: 4000, z: 0), reduceMotion: true)
                #expect(bunting.orientation.act(SIMD3<Float>(0,-1,0)).x > 0)
                scene.setWind(.init(x: -4000, z: 0), reduceMotion: true)
                #expect(bunting.orientation.act(SIMD3<Float>(0,-1,0)).x < 0)
            }
        }
        try await ArcheryAssets.prepare()
    }

    @MainActor @Test func 온라인_양쪽과_관전은_같은_씨앗을_쓴다() throws {
        let host = UUID(), guest = UUID()
        let log = MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 19))
        let row = MatchRow(id: UUID(), code: "000000", hostUid: host, guestUid: guest, hostName: "가", guestName: "나",
                           log: try log.encoded(), eventCount: 0, status: "playing", totals: nil, turnSeat: 0, game: "archery")
        for (uid, spectating) in [(host,false),(guest,false),(UUID(),true)] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush"])
            defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
            #expect(container.openFakeOnlineClock(row: row, localUid: uid, spectating: spectating) != nil)
            guard case .playingArchery(let match) = container.status else { Issue.record("온라인 판을 열지 못했다"); continue }
            #expect(match.archeryVenue == nil)
            #expect(ArcheryVenue.resolve(seed: try #require(match.state.seed), selected: match.archeryVenue) == .coast)
        }
    }

}
