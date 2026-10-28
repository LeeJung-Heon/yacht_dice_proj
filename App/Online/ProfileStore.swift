import Foundation
import Observation
import Supabase
import UIKit

/// 서버 `accounts`에서 남에게 보이는 열만 읽은 줄.
struct AccountProfileRow: Decodable, Equatable, Sendable {
    let uid: UUID
    let nickname: String?
    let tag: Int?
    let avatarStyle: Int
    let nicknameHidden: Bool
    let photoHidden: Bool
    let moderationHold: Bool

    enum CodingKeys: String, CodingKey {
        case uid, nickname, tag
        case avatarStyle = "avatar_style", nicknameHidden = "nickname_hidden"
        case photoHidden = "photo_hidden", moderationHold = "moderation_hold"
    }

    /// 신고로 가려진 닉네임은 `플레이어#번호`다. 서버 `account_display_name`과 같다.
    var displayName: String? {
        guard let nickname, let tag else { return nil }
        return "\(nicknameHidden ? "플레이어" : nickname)#\(String(format: "%04d", tag))"
    }
}

/// 이름 카드에 그릴 상대의 모습.
struct PublicProfile: Equatable {
    let uid: UUID
    let displayName: String?
    let avatarStyle: Int
    let photo: UIImage?
}

struct ReportKey: Hashable, Sendable {
    let target: UUID
    let kind: String
}

/// 관리 화면의 신고 한 묶음. 서버 `admin_reports`의 한 항목이다.
struct AdminReport: Decodable, Equatable, Identifiable, Sendable {
    let target: UUID
    let kind: String
    let count: Int
    let notes: [String]?
    let displayName: String?
    let photo: String?
    let suspended: Bool
    var id: String { "\(target.uuidString)-\(kind)" }
}

/// 프로필 읽기와 사진 올리기. 실제로는 Supabase, 시험과 고정 화면에서는 대역이다.
@MainActor
protocol ProfileBackend: AnyObject {
    func profiles(_ uids: [UUID]) async -> [AccountProfileRow]?
    func photos(_ uids: [UUID]) async -> [UUID: Data]?
    func myBlocks() async -> Set<UUID>?
    func myReports() async -> Set<ReportKey>?
    func uploadPhoto(base64: String?) async throws
    func report(_ target: UUID, kind: String, note: String?) async throws
    func setBlocked(_ target: UUID, _ blocked: Bool) async throws
    func amIAdmin() async -> Bool
    func adminReports() async throws -> [AdminReport]
    func adminResolve(_ target: UUID, action: String) async throws
}

/// 이름 카드와 프로필이 보는 프로필 캐시. 같은 사람을 두 번 읽지 않고, 내가 신고했거나 차단한 사람의 사진은 내 화면에서 바로 감춘다.
@MainActor
@Observable
final class ProfileStore {
    private let backend: ProfileBackend
    private(set) var rows: [UUID: AccountProfileRow] = [:]
    private var images: [UUID: UIImage] = [:]
    private var requested: Set<UUID> = []
    private(set) var blocked: Set<UUID> = []
    private(set) var reported: Set<ReportKey> = []
    let myUid: () -> UUID?

    init(backend: ProfileBackend, myUid: @escaping () -> UUID?) {
        self.backend = backend
        self.myUid = myUid
    }

    func profile(for uid: UUID) -> PublicProfile? {
        guard let row = rows[uid] else { return nil }
        let hidden = blocked.contains(uid) || reported.contains(ReportKey(target: uid, kind: "photo"))
        return PublicProfile(uid: uid, displayName: row.displayName, avatarStyle: row.avatarStyle, photo: hidden ? nil : images[uid])
    }

    /// 아직 읽지 않은 사람만 읽는다.
    func load(_ uids: [UUID]) async {
        let missing = Array(Set(uids).subtracting(requested))
        guard !missing.isEmpty else { return }
        requested.formUnion(missing)
        if let fetched = await backend.profiles(missing) { for row in fetched { rows[row.uid] = row } }
        if let photos = await backend.photos(missing) {
            for (uid, data) in photos { images[uid] = UIImage(data: data) }
        }
    }

    /// 내 차단·신고 목록을 다시 읽는다.
    func refreshSafety() async {
        if let blocks = await backend.myBlocks() { blocked = blocks }
        if let reports = await backend.myReports() { reported = reports }
    }

    /// 내 사진을 바꾼다. nil이면 지우고 기본 아바타로 돌아간다.
    func setPhoto(_ image: UIImage?) async throws {
        var base64: String?
        if let image {
            guard let data = PhotoCropper.square256JPEG(image) else { throw SupabaseService.ServiceError.invalidPhoto }
            base64 = data.base64EncodedString()
        }
        try await backend.uploadPhoto(base64: base64)
        guard let me = myUid() else { return }
        requested.remove(me); images[me] = nil
        await load([me])
    }

    /// 차단·신고처럼 내 화면의 가림이 바뀐 뒤 그 사람을 다시 읽는다.
    func reload(_ uid: UUID) async {
        requested.remove(uid); images[uid] = nil
        await load([uid])
    }

    /// 상대를 신고한다. 사진 신고는 내 화면에서 그 사진을 바로 감춘다.
    func report(_ target: UUID, kind: String) async throws {
        try await backend.report(target, kind: kind, note: nil)
        reported.insert(ReportKey(target: target, kind: kind))
    }

    func setBlocked(_ target: UUID, _ isBlocked: Bool) async throws {
        try await backend.setBlocked(target, isBlocked)
        if isBlocked { blocked.insert(target) } else { blocked.remove(target) }
        await reload(target)
    }

    // MARK: 관리자

    private(set) var isAdmin = false
    private(set) var adminReports: [AdminReport] = []

    func refreshAdmin() async {
        isAdmin = await backend.amIAdmin()
        if isAdmin { adminReports = (try? await backend.adminReports()) ?? adminReports }
    }

    func resolve(_ report: AdminReport, action: String) async throws {
        try await backend.adminResolve(report.target, action: action)
        adminReports = (try? await backend.adminReports()) ?? adminReports.filter { $0 != report }
        await reload(report.target)
    }
}

extension SupabaseService: ProfileBackend {
    private struct PhotoRow: Decodable { let uid: UUID; let image: String }
    private struct BlockRow: Decodable { let blocked: UUID }
    private struct ReportRow: Decodable { let target: UUID; let kind: String }

    func profiles(_ uids: [UUID]) async -> [AccountProfileRow]? {
        try? await client.from("accounts").select("uid,nickname,tag,avatar_style,nickname_hidden,photo_hidden,moderation_hold")
            .in("uid", values: uids.map(\.uuidString)).execute().value
    }

    func photos(_ uids: [UUID]) async -> [UUID: Data]? {
        let rows: [PhotoRow]? = try? await client.from("account_photos").select("uid,image")
            .in("uid", values: uids.map(\.uuidString)).execute().value
        return rows.map { Dictionary($0.compactMap { row in Data(base64Encoded: row.image).map { (row.uid, $0) } }, uniquingKeysWith: { $1 }) }
    }

    func myBlocks() async -> Set<UUID>? {
        let rows: [BlockRow]? = try? await client.from("blocks").select("blocked").execute().value
        return rows.map { Set($0.map(\.blocked)) }
    }

    func myReports() async -> Set<ReportKey>? {
        let rows: [ReportRow]? = try? await client.from("reports").select("target,kind").execute().value
        return rows.map { Set($0.map { ReportKey(target: $0.target, kind: $0.kind) }) }
    }

    func report(_ target: UUID, kind: String, note: String?) async throws {
        struct Params: Encodable {
            let target: UUID; let kind: String; let note: String?
            enum CodingKeys: String, CodingKey { case target = "p_target", kind = "p_kind", note = "p_note" }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(target, forKey: .target); try c.encode(kind, forKey: .kind); try c.encode(note, forKey: .note)
            }
        }
        do { try await client.rpc("report_account", params: Params(target: target, kind: kind, note: note)).execute() }
        catch { throw Self.mappedError(error) }
    }

    func setBlocked(_ target: UUID, _ blocked: Bool) async throws {
        guard let me = uid else { throw ServiceError.accountRequired }
        struct Block: Encodable { let blocker: UUID; let blocked: UUID }
        if blocked {
            try await client.from("blocks").upsert(Block(blocker: me, blocked: target), ignoreDuplicates: true).execute()
        } else {
            try await client.from("blocks").delete().eq("blocked", value: target.uuidString).execute()
        }
    }

    func amIAdmin() async -> Bool { isAdmin }

    func adminReports() async throws -> [AdminReport] {
        try await client.rpc("admin_reports").execute().value
    }

    func adminResolve(_ target: UUID, action: String) async throws {
        try await client.rpc("admin_resolve", params: ["p_target": target.uuidString, "p_action": action]).execute()
    }

    func uploadPhoto(base64: String?) async throws {
        struct Params: Encodable {
            let image: String?
            enum CodingKeys: String, CodingKey { case image = "p_image" }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(image, forKey: .image)
            }
        }
        do { try await client.rpc("set_photo", params: Params(image: base64)).execute() }
        catch { throw Self.mappedError(error) }
    }
}

/// UI 시험의 고정 프로필. `-fakeAccountPhoto`는 모두에게 사진을, `-fakeOpponentHidden`은 닉네임 가림을,
/// `-fakeBlocked`는 차단한 사람 하나를, `-fakeAdmin`은 관리자와 신고 하나를 준다.
@MainActor
final class FixtureProfileBackend: ProfileBackend {
    private let withPhoto: Bool
    private let hidden: Bool
    private var blocks: Set<UUID>
    private let admin: Bool
    private var reports: [AdminReport]
    static let blockedUID = UUID(uuidString: "00000000-0000-4000-8000-0000000b10c0")!
    init(arguments: [String]) {
        withPhoto = arguments.contains("-fakeAccountPhoto"); hidden = arguments.contains("-fakeOpponentHidden")
        blocks = arguments.contains("-fakeBlocked") ? [Self.blockedUID] : []
        admin = arguments.contains("-fakeAdmin")
        reports = admin ? [AdminReport(target: Self.blockedUID, kind: "photo", count: 3, notes: ["사유"], displayName: "상대#0007",
                                       photo: nil, suspended: false)] : []
    }
    static func wanted(_ arguments: [String]) -> Bool {
        ["-fakeAccount", "-fakeSignedOut", "-fakeTransfer", "-fakeOnlineMenu", "-fakeOnlineClock", "-fakeAccountPhoto"].contains { arguments.contains($0) }
    }
    func report(_ target: UUID, kind: String, note: String?) async throws {}
    func setBlocked(_ target: UUID, _ blocked: Bool) async throws { if blocked { blocks.insert(target) } else { blocks.remove(target) } }
    func amIAdmin() async -> Bool { admin }
    func adminReports() async throws -> [AdminReport] { reports }
    func adminResolve(_ target: UUID, action: String) async throws { reports.removeAll { $0.target == target } }
    func profiles(_ uids: [UUID]) async -> [AccountProfileRow]? {
        uids.map { AccountProfileRow(uid: $0, nickname: "상대", tag: 7, avatarStyle: Int($0.uuid.0 % 8),
                                     nicknameHidden: hidden, photoHidden: false, moderationHold: false) }
    }
    func photos(_ uids: [UUID]) async -> [UUID: Data]? {
        guard withPhoto else { return [:] }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).jpegData(withCompressionQuality: 0.8) { ctx in
            UIColor(red: 0.55, green: 0.35, blue: 0.75, alpha: 1).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            UIColor.white.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 20, y: 12, width: 24, height: 24))
            ctx.cgContext.fillEllipse(in: CGRect(x: 8, y: 40, width: 48, height: 40))
        }
        return Dictionary(uniqueKeysWithValues: uids.map { ($0, data) })
    }
    func myBlocks() async -> Set<UUID>? { blocks }
    func myReports() async -> Set<ReportKey>? { [] }
    func uploadPhoto(base64: String?) async throws {}
}

/// 가운데를 정사각형으로 잘라 256×256 JPEG로 줄인다. 64KB를 넘으면 품질을 낮춰 다시 만든다.
enum PhotoCropper {
    static func square256JPEG(_ image: UIImage) -> Data? {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { _ in
            let scale = 256 / side
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (256 - size.width) / 2, y: (256 - size.height) / 2, width: size.width, height: size.height))
        }
        for quality in [0.8, 0.6, 0.4, 0.25] {
            if let data = scaled.jpegData(compressionQuality: quality), data.count <= 65_536 { return data }
        }
        return nil
    }
}
