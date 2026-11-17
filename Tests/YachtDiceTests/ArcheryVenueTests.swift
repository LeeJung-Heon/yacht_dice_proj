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
            #expect(scene.root.findEntity(named: venue.assetName) != nil)
            #expect(SnakesAssetMetrics.measure(scene.root).textureBytes <= 24 * 1024 * 1024)
            if venue != .dusk {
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

    @MainActor @Test func 메뉴_선택은_저장과_이어하기에_남는다() async throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "archery.venue")
        defer { defaults.set(previous, forKey: "archery.venue") }
        for venue in ArcheryVenue.allCases {
            for bot in [false, true] {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let store = MatchStore(directory: directory)
                let container = AppContainer(store: store, arguments: ["-noGameCenter", "-noPush"])
                defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
                defaults.set(venue.rawValue, forKey: "archery.venue")
                if bot { container.startArcheryBot(.easy) }
                else { container.startArcheryLocal(names: ["가", "나"]) }
                #expect(store.load()?.archeryVenue == venue.rawValue)
                container.returnToMenu()
                defaults.set("random", forKey: "archery.venue")
                container.resumeSavedGame()
                guard case .playingArchery(let match) = container.status else {
                    Issue.record("저장한 경기를 열지 못했다"); continue
                }
                #expect(match.archeryVenue == venue.rawValue)
                try await ArcheryAssets.prepare(venue: venue)
                await ArcheryFieldTextures.prepare()
                let scene = ArcheryScene(venue: ArcheryVenue.resolve(seed: 19, selected: match.archeryVenue))
                #expect(scene.root.findEntity(named: venue.assetName) != nil)
            }
        }
    }

    @MainActor @Test func 다음_판은_무작위로_정했던_사로도_유지한다() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = MatchStore(directory: directory)
        let log = MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 19))
        var record = MatchRecord(game: "archery", mode: .passAndPlay(names: ["가", "나"]),
                                 participants: [.human(name: "가"), .human(name: "나")], moveLog: try log.encoded())
        record.archeryVenue = "random"
        try store.save(record)
        let container = AppContainer(store: store, arguments: ["-noGameCenter", "-noPush"])
        defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
        container.resumeSavedGame()
        container.archeryAgain()
        guard case .playingArchery(let match) = container.status else { Issue.record("다음 판이 없다"); return }
        #expect(match.archeryVenue == "coast")
        #expect(store.load()?.archeryVenue == "coast")
    }

    @MainActor @Test func 연기의_투명도_지도를_보존한다() async throws {
        func material(in node: Entity) -> (any Material)? {
            node.components[ModelComponent.self]?.materials.first ?? node.children.compactMap { material(in: $0) }.first
        }
        let url = try #require(Bundle.main.url(forResource: "range-snow", withExtension: "usdz"))
        let source = try await Entity(contentsOf: url)
        let raw = try #require(source.findEntity(named: "static__glow_smoke"))
        let pbr = try #require(material(in: raw) as? PhysicallyBasedMaterial)
        guard case .transparent(let original) = pbr.blending else { Issue.record("연기 원본이 불투명하다"); return }
        #expect(original.texture != nil)
        #expect(original.scale > 0)
        try await ArcheryAssets.prepare(venue: .snow)
        let smoke = try #require(ArcheryAssets.copy("range-snow").findEntity(named: "static__glow_smoke"))
        let unlit = try #require(material(in: smoke) as? UnlitMaterial)
        guard case .transparent(let converted) = unlit.blending else { Issue.record("변환한 연기가 불투명하다"); return }
        #expect(converted.texture != nil)
        #expect(unlit.color.tint.cgColor.alpha > 0)
        #expect(unlit.opacityThreshold == nil)
        #expect(converted.scale == original.scale)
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
    @MainActor @Test func 서버_사로는_온라인_양쪽과_관전에_적용된다() throws {
        let host = UUID(), guest = UUID()
        let log = MoveLog<Archery>(opening: .init(firstSeat: 0, seed: 19))
        let row = MatchRow(id: UUID(), code: "000000", hostUid: host, guestUid: guest, hostName: "가", guestName: "나",
                           log: try log.encoded(), eventCount: 0, status: "playing", totals: nil, turnSeat: 0, game: "archery")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["archery_venue"] = "snow"
        let selected = try JSONDecoder().decode(MatchRow.self, from: JSONSerialization.data(withJSONObject: json))
        for (uid, spectating) in [(host,false),(guest,false),(UUID(),true)] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let container = AppContainer(store: MatchStore(directory: directory), arguments: ["-noGameCenter", "-noPush"])
            defer { container.returnToHub(); try? FileManager.default.removeItem(at: directory) }
            #expect(container.openFakeOnlineClock(row: selected, localUid: uid, spectating: spectating) != nil)
            guard case .playingArchery(let match) = container.status else { Issue.record("온라인 판을 열지 못했다"); continue }
            #expect(match.archeryVenue == "snow")
            #expect(ArcheryVenue.resolve(seed: try #require(match.state.seed), selected: match.archeryVenue) == .snow)
        }
    }

}
