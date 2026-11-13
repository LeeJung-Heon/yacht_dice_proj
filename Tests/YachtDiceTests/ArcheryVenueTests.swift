import Foundation
import Testing
@testable import YachtDice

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
    @Test func 선택은_기록에_남고_예전_기록은_무작위다() throws {
        var record = MatchRecord(mode: .passAndPlay(names: ["가", "나"]))
        record.archeryVenue = "snow"
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(MatchRecord.self, from: data).archeryVenue == "snow")
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "archeryVenue")
        #expect(try JSONDecoder().decode(MatchRecord.self, from: JSONSerialization.data(withJSONObject: object)).archeryVenue == nil)
    }

    @MainActor @Test func 사로를_교체하면_이전_원본을_놓는다() async throws {
        for venue in ArcheryVenue.allCases {
            try await ArcheryAssets.prepare(venue: venue)
            #expect(ArcheryAssets.retainedRanges == [venue.assetName])
            #expect(!ArcheryAssets.copy(venue.assetName).children.isEmpty)
        }
        try await ArcheryAssets.prepare()
    }

}
