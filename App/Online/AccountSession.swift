import AuthenticationServices
import Foundation
import Observation

/// 화면이 보는 계정 상태. 실제로는 `SupabaseService`를 따르고, UI 시험의 고정 인자가 있으면 네트워크 없이 흉내 낸다.
@MainActor
@Observable
final class AccountSession {
    private let service: SupabaseService
    private var fixture: Fixture?
    /// 로그인 뒤 푸시·Game Center·전적을 맞추는 일. `AppContainer`가 넣는다.
    var afterSignIn: () async -> Void = {}
    /// 허브에 잠깐 띄우는 안내. 기록을 옮겼을 때 "이 기기의 기록을 계정으로 옮겼다".
    var notice: String?
    /// Apple이 준 이름에서 닉네임 칸에 미리 채울 값.
    private(set) var suggestedNickname = ""

    static let transferNotice = "이 기기의 기록을 계정으로 옮겼다"
    static let transferPendingNotice = "기록을 아직 옮기지 못했다. 앱을 다시 열면 이어서 옮긴다"

    init(service: SupabaseService, arguments: [String]) {
        self.service = service
        self.fixture = Fixture.from(arguments)
        if arguments.contains("-fakeTransfer") { notice = Self.transferNotice }
    }

    var isSignedIn: Bool { fixture.map { $0.name != nil || $0.signedIn } ?? service.isAccount }
    var displayName: String? { fixture.map(\.name) ?? service.account?.displayName }
    var needsNickname: Bool { isSignedIn && displayName == nil }
    var isFixture: Bool { fixture != nil }

    /// Apple 로그인 시트의 결과를 받는다. 기록을 옮겼으면 안내를 띄운다.
    func complete(_ credential: ASAuthorizationAppleIDCredential, rawNonce: String) async throws {
        guard let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
            throw SupabaseService.ServiceError.notSignedIn
        }
        suggestedNickname = Self.nicknameSuggestion(from: credential.fullName)
        let summary = try await service.signInWithApple(idToken: idToken, rawNonce: rawNonce)
        if let summary, !summary.isEmpty { notice = Self.transferNotice }
        else if service.transferPending { notice = Self.transferPendingNotice }
        await afterSignIn()
    }

    func setNickname(_ nickname: String) async throws {
        if var fixture {
            guard nickname.range(of: "^[가-힣A-Za-z0-9]{2,10}$", options: .regularExpression) != nil else {
                throw SupabaseService.ServiceError.invalidNickname
            }
            fixture.name = "\(nickname)#\(fixture.tag)"
            self.fixture = fixture
            return
        }
        try await service.setNickname(nickname)
    }

    var currentNickname: String { displayName.map { String($0.split(separator: "#").first ?? "") } ?? suggestedNickname }

    func signOut() async {
        if fixture != nil { fixture = Fixture(name: nil, tag: "0042", signedIn: false); return }
        await service.signOut(releasingDeviceToken: PushRegistration.shared.currentDeviceToken)
        await afterSignIn()
    }

    /// 앱 안 계정 삭제. Apple 재로그인이 준 인증 코드로 서버가 Apple 토큰을 철회한 뒤 지운다.
    func deleteAccount(authorizationCode: String) async throws {
        if fixture != nil { fixture = Fixture(name: nil, tag: "0042", signedIn: false); return }
        try await service.deleteAccount(authorizationCode: authorizationCode)
        await afterSignIn()
    }

    /// Apple 이름의 허용 글자만 남겨 열 자 안으로 줄인다.
    nonisolated static func nicknameSuggestion(from name: PersonNameComponents?) -> String {
        guard let name else { return "" }
        let raw = [name.familyName, name.givenName].compactMap { $0 }.joined()
        let allowed = raw.filter { $0.isLetter || $0.isNumber }.filter {
            String($0).range(of: "^[가-힣A-Za-z0-9]$", options: .regularExpression) != nil
        }
        return String(allowed.prefix(10))
    }

    /// `-fakeAccount 닉네임#0042`, `-fakeSignedOut`, `-fakeTransfer`, 그리고 기존 `-fakeOnlineMenu`(계정 "나#0001").
    struct Fixture {
        var name: String?
        var tag: String
        var signedIn: Bool

        static func from(_ arguments: [String]) -> Fixture? {
            if let i = arguments.firstIndex(of: "-fakeAccount"), arguments.indices.contains(i + 1) {
                let name = arguments[i + 1]
                return Fixture(name: name, tag: String(name.split(separator: "#").last ?? "0042"), signedIn: true)
            }
            if arguments.contains("-fakeTransfer") { return Fixture(name: "주사위#0042", tag: "0042", signedIn: true) }
            if arguments.contains("-fakeSignedOut") { return Fixture(name: nil, tag: "0042", signedIn: false) }
            if arguments.contains("-fakeOnlineMenu") { return Fixture(name: "나#0001", tag: "0001", signedIn: true) }
            return nil
        }
    }
}
