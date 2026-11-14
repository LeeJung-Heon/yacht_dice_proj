import Testing
import UIKit
import GameCore
@testable import YachtDice

@MainActor struct SnakesLoadingTests {
    @Test func 배경과_말_그림을_번들에서_읽는다() {
        for map in ["gym", "ice", "pool", "workshop", "moon"] {
            #expect(UIImage(named: "snakes-loading-\(map).jpg") != nil)
        }
        for token in ["circle", "square", "triangle", "diamond"] {
            #expect(UIImage(named: "snakes-loading-token.\(token).png") != nil)
        }
    }
    @Test func 빠른_준비는_덮개를_띄우지_않는다() {
        #expect(!SceneLoadingTiming.shouldShow(elapsed: 0.199, ready: false))
        #expect(!SceneLoadingTiming.shouldShow(elapsed: 0.2, ready: true))
        #expect(SceneLoadingTiming.shouldShow(elapsed: 0.2, ready: false))
        #expect(SceneLoadingTiming.remainingVisible(elapsed: 0.1) == 0.5)
        #expect(SceneLoadingTiming.remainingVisible(elapsed: 0.6) == 0)
        #expect(SceneLoadingTiming.remainingVisible(elapsed: 1) == 0)
    }
    @Test func 빠른_준비와_최소_노출을_실제_덮개에_적용한다() async throws {
        let loading = SnakesLoading()
        loading.begin()
        loading.rendered(reduced: true) {}
        try await Task.sleep(for: .milliseconds(300))
        #expect(loading.ready && !loading.visible)
        loading.begin()
        try await Task.sleep(for: .milliseconds(250))
        #expect(loading.visible && !loading.ready)
        loading.rendered(reduced: true) {}
        try await Task.sleep(for: .milliseconds(300))
        #expect(loading.visible && !loading.ready)
        try await Task.sleep(for: .milliseconds(450))
        #expect(loading.ready && !loading.visible)
    }
    @Test func 흐림이_끝날_때까지_덮개를_제거하지_않는다() async throws {
        for reduced in [false, true] {
            let loading = SnakesLoading()
            loading.begin()
            try await Task.sleep(for: .milliseconds(900))
            var completed = false
            loading.rendered(reduced: reduced) { completed = true }
            try await Task.sleep(for: .milliseconds(60))
            #expect(loading.visible && !loading.ready && !completed)
            try await Task.sleep(for: .milliseconds(300))
            #expect(!loading.visible && loading.ready && completed)
        }
    }
    @Test func 실패_재시도와_취소가_이전_완료를_무효화한다() async throws {
        let loading = SnakesLoading()
        loading.begin(); loading.fail()
        #expect(loading.failed && loading.visible)
        loading.begin()
        #expect(!loading.failed && !loading.visible)
        var completed = false
        loading.rendered(reduced: true) { completed = true }
        loading.cancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(!completed && !loading.ready)
    }
    @Test func 덮개_중_사건은_재생하지_않고_최신_칸을_반영한다() async {
        let first = SnakesFixtureScene.onlineMyTurn.model
        var latest = first
        latest.seats[0].cell = 27
        latest.events = [.walked(seat: 0, path: [5, 6]), .climbed(seat: 0, from: 6, to: 27)]
        var sounds = 0
        let playback = SnakesPlayback(model: first, onSound: { _ in sounds += 1 })
        playback.synchronize(latest)
        await playback.waitUntilIdle()
        #expect(playback.model.seats[0].cell == 27)
        #expect(playback.motion == nil)
        #expect(!playback.isPlaying)
        #expect(sounds == 0)
    }
    @Test func 중복_미리읽기와_원본_보관_상한을_지킨다() async throws {
        async let a: Void = SnakesAssets.preload(["tokens", "gym"])
        async let b: Void = SnakesAssets.preload(["tokens", "gym"])
        _ = try await (a,b)
        let time = SnakesAssets.loadMilliseconds["gym"]
        try await SnakesAssets.preload(["tokens", "gym"])
        #expect(SnakesAssets.loadMilliseconds["gym"] == time)
        for name in ["ice", "pool", "workshop", "moon"] {
            try await SnakesAssets.preload(["tokens", name])
            #expect(SnakesAssets.cachedNames.count <= 3)
            #expect(SnakesAssets.cachedNames.contains("tokens"))
            #expect(SnakesAssets.cachedNames.contains(name))
        }
    }
    @Test func 실패한_읽기는_다음_시도를_막지_않는다() async throws {
        for _ in 0..<2 {
            do { try await SnakesAssets.preload(["없는_모델"]); Issue.record("읽기가 실패해야 한다") }
            catch { }
        }
        try await SnakesAssets.preload(["tokens", "gym"])
        #expect(SnakesAssets.cachedNames.contains("gym"))
    }
}
