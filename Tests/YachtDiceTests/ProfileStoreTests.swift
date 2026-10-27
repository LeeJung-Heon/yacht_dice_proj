import Foundation
import Testing
import UIKit
@testable import YachtDice

@MainActor
private final class CountingBackend: ProfileBackend {
    var profileCalls: [[UUID]] = []
    var rows: [AccountProfileRow] = []
    var photos: [UUID: Data] = [:]
    var blocks: Set<UUID> = []
    var reports: Set<ReportKey> = []
    func profiles(_ uids: [UUID]) async -> [AccountProfileRow]? { profileCalls.append(uids); return rows.filter { uids.contains($0.uid) } }
    func photos(_ uids: [UUID]) async -> [UUID: Data]? { photos.filter { uids.contains($0.key) } }
    func myBlocks() async -> Set<UUID>? { blocks }
    func myReports() async -> Set<ReportKey>? { reports }
    func uploadPhoto(base64: String?) async throws {}
    func report(_ target: UUID, kind: String, note: String?) async throws {}
    func setBlocked(_ target: UUID, _ blocked: Bool) async throws {}
    func amIAdmin() async -> Bool { false }
    func adminReports() async throws -> [AdminReport] { [] }
    func adminResolve(_ target: UUID, action: String) async throws {}
}

@Suite("프로필 캐시") @MainActor
struct ProfileStoreTests {
    private let a = UUID(), b = UUID(), c = UUID()
    private func row(_ uid: UUID, _ nickname: String, hidden: Bool = false) -> AccountProfileRow {
        AccountProfileRow(uid: uid, nickname: nickname, tag: 7, avatarStyle: 2, nicknameHidden: hidden, photoHidden: false, moderationHold: false)
    }
    private func jpeg() -> Data { UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).jpegData(withCompressionQuality: 0.8) { ctx in UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) } }

    @Test func 같은_uid는_한_번만_읽는다() async {
        let backend = CountingBackend(); backend.rows = [row(a, "가나")]
        let store = ProfileStore(backend: backend, myUid: { nil })
        await store.load([a]); await store.load([a, a])
        #expect(backend.profileCalls == [[a]])
        #expect(store.profile(for: a)?.displayName == "가나#0007")
    }

    @Test func 신고했거나_차단한_상대의_사진은_보이지_않는다() async {
        let backend = CountingBackend()
        backend.rows = [row(a, "하나"), row(b, "둘째"), row(c, "셋째")]
        backend.photos = [a: jpeg(), b: jpeg(), c: jpeg()]
        backend.blocks = [b]; backend.reports = [ReportKey(target: c, kind: "photo")]
        let store = ProfileStore(backend: backend, myUid: { nil })
        await store.refreshSafety(); await store.load([a, b, c])
        #expect(store.profile(for: a)?.photo != nil)
        #expect(store.profile(for: b)?.photo == nil)
        #expect(store.profile(for: c)?.photo == nil)
    }

    @Test func 가려진_닉네임은_플레이어_번호다() async {
        let backend = CountingBackend(); backend.rows = [row(a, "나쁜말", hidden: true)]
        let store = ProfileStore(backend: backend, myUid: { nil })
        await store.load([a])
        #expect(store.profile(for: a)?.displayName == "플레이어#0007")
    }

    @Test func 좌석_아바타는_온라인일_때_원격은_그_uid_나는_내_uid다() {
        let me = UUID()
        #expect(SeatAvatar.uid(for: .remote(playerID: a.uuidString, name: "상대"), online: true, myUid: me) == a)
        #expect(SeatAvatar.uid(for: .human(name: "나"), online: true, myUid: me) == me)
        #expect(SeatAvatar.uid(for: .human(name: "나"), online: false, myUid: me) == nil)
        #expect(SeatAvatar.uid(for: .bot(.easy), online: true, myUid: me) == nil)
    }
}

@Suite("사진 자르기")
struct PhotoCropperTests {
    private func noisy(_ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            var generator = SystemRandomNumberGenerator()
            for x in stride(from: 0, to: Int(size.width), by: 4) {
                for y in stride(from: 0, to: Int(size.height), by: 4) {
                    UIColor(red: .random(in: 0...1, using: &generator), green: .random(in: 0...1, using: &generator),
                            blue: .random(in: 0...1, using: &generator), alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        }
    }

    @Test func 가로와_세로_사진_모두_256_정사각_64KB_이하다() throws {
        for size in [CGSize(width: 1200, height: 600), CGSize(width: 500, height: 1500)] {
            let data = try #require(PhotoCropper.square256JPEG(noisy(size)))
            #expect(data.count <= 65_536)
            let image = try #require(UIImage(data: data))
            #expect(image.size.width * image.scale == 256 && image.size.height * image.scale == 256)
            #expect(data.prefix(3) == Data([0xFF, 0xD8, 0xFF]))
        }
    }
}
