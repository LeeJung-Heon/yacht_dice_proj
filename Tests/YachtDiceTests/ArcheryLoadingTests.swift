import Testing
import UIKit
@testable import YachtDice

@MainActor struct ArcheryLoadingTests {
    @Test func 사로별_세로_그림을_번들에서_읽는다() throws {
        for venue in ArcheryVenue.allCases {
            let image = try #require(UIImage(named: "\(venue.rawValue)-portrait.jpg"))
            #expect(image.size.height > image.size.width)
        }
    }

    @Test func 빠른_준비는_덮개와_흐림을_생략한다() async throws {
        let loading = ArcheryLoading()
        var completed = false
        loading.begin(); loading.rendered(reduced: false) { completed = true }
        try await Task.sleep(for: .milliseconds(100))
        #expect(loading.ready && !loading.visible && completed)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!loading.visible)
    }

    @Test func 최소_노출과_흐림이_끝나야_입력을_연다() async throws {
        for reduced in [false, true] {
            let loading = ArcheryLoading()
            loading.begin()
            try await Task.sleep(for: .milliseconds(250))
            #expect(loading.visible && !loading.ready)
            var completed = false
            loading.rendered(reduced: reduced) { completed = true }
            try await Task.sleep(for: .milliseconds(400))
            #expect(loading.visible && !loading.ready && !completed)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!loading.visible && loading.ready && completed)
            #expect(loading.opacity == 0)
        }
    }

    @Test func 흐림_도중에도_덮개를_유지한다() async throws {
        let loading = ArcheryLoading()
        loading.begin()
        try await Task.sleep(for: .milliseconds(900))
        loading.rendered(reduced: false) {}
        try await Task.sleep(for: .milliseconds(90))
        #expect(loading.visible && !loading.ready)
        #expect(loading.opacity > 0 && loading.opacity < 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(loading.ready && !loading.visible)
    }

    @Test func 실패와_재시도_취소는_이전_완료를_무효화한다() async throws {
        let loading = ArcheryLoading()
        loading.begin(); loading.fail()
        #expect(loading.failed && loading.visible && !loading.ready)
        loading.begin()
        #expect(!loading.failed && !loading.visible)
        var completed = false
        loading.rendered(reduced: true) { completed = true }
        loading.cancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(!completed && !loading.ready)
    }
}
