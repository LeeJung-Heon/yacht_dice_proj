import Foundation
import Supabase
import UIKit
import UserNotifications

/// 알림 권한을 묻고 APNs 토큰을 `device_tokens`에 올리며, 알림을 탭하면 그 판을 연다.
///
/// 앱이 뒤에 있거나 닫혀 있을 때 상대가 턴을 끝내면 서버 웹훅이 이 기기로 "내 차례"를 보낸다.
@MainActor
final class PushRegistration: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushRegistration()

    override init() { super.init() }

    /// 알림을 탭했을 때 열 매치. `AppContainer`가 건다. 아직 없으면 `pendingMatchID`에 두었다가 걸릴 때 넘긴다.
    /// 신고 푸시(`admin: true`)를 누르면 관리 화면을 연다.
    var onOpenAdmin: (() -> Void)?

    var onOpenMatch: ((UUID) -> Void)? {
        didSet { flushPending() }
    }
    /// 초대 알림을 탭했을 때 그 초대의 수락·거절 팝업을 연다. 아직 없으면 `pendingInviteID`에 두었다가 걸릴 때 넘긴다.
    var onOpenInvite: ((UUID) -> Void)? {
        didSet { flushPendingInvite() }
    }
    /// 앱이 앞에 있을 때 초대 알림이 오면 허브의 초대 숫자를 바로 고친다.
    var onInviteArrived: (() -> Void)?
    private var pendingInviteID: UUID?
    /// 지금 열려 있는 매치. 그 판의 알림은 앞에서 띄우지 않는다.
    var currentMatchID: (() -> UUID?)?
    private var pendingMatchID: UUID?
    private var deviceToken: String?
    private var service: SupabaseService?
    private(set) var lastError: String?

    /// 권한을 묻고(처음 한 번) 원격 알림을 등록한다. 토큰은 `didRegister(token:)`로 온다.
    func requestAndRegister(service: SupabaseService) async {
        self.service = service
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else { return }
        } catch {
            lastError = "\(error)"
            return
        }
        UIApplication.shared.registerForRemoteNotifications()
        await upsertIfReady()
    }

    /// `AppDelegate`가 APNs 토큰을 받으면 부른다.
    func didRegister(token data: Data) {
        deviceToken = data.map { String(format: "%02x", $0) }.joined()
        Task { await upsertIfReady() }
    }

    /// 로그인으로 uid가 바뀌면 이 기기의 토큰을 새 계정에 다시 올린다.
    func accountChanged() async {
        await upsertIfReady()
    }

    func didFailToRegister(_ error: any Error) {
        lastError = "\(error)"
    }

    /// 로그아웃할 때 서버에서 지울 이 기기의 토큰.
    var currentDeviceToken: String? { deviceToken }

    private func upsertIfReady() async {
        guard let token = deviceToken, let service, service.isAccount else { return }
        do {
            try await service.registerDeviceToken(token)
            lastError = nil
        } catch {
            lastError = "\(error)"
        }
    }

    /// 알림 페이로드에서 매치 ID를 꺼낸다. `AppDelegate`와 테스트가 쓴다.
    nonisolated static func matchID(from userInfo: [AnyHashable: Any]) -> UUID? {
        (userInfo["matchID"] as? String).flatMap(UUID.init(uuidString:))
    }

    /// 초대 알림 페이로드에서 초대 ID를 꺼낸다.
    nonisolated static func inviteID(from userInfo: [AnyHashable: Any]) -> UUID? {
        (userInfo["inviteID"] as? String).flatMap(UUID.init(uuidString:))
    }

    func open(inviteID: UUID) {
        if let onOpenInvite {
            onOpenInvite(inviteID)
        } else {
            pendingInviteID = inviteID
        }
    }

    private func flushPendingInvite() {
        guard let id = pendingInviteID, let onOpenInvite else { return }
        pendingInviteID = nil
        onOpenInvite(id)
    }

    func open(matchID: UUID) {
        if let onOpenMatch {
            onOpenMatch(matchID)
        } else {
            pendingMatchID = matchID
        }
    }

    private func flushPending() {
        guard let id = pendingMatchID, let onOpenMatch else { return }
        pendingMatchID = nil
        onOpenMatch(id)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        if userInfo["admin"] as? Bool == true {
            await MainActor.run { onOpenAdmin?() }
            return
        }
        if let invite = Self.inviteID(from: userInfo) {
            // 누른 초대 알림은 알림 센터에서도 지우고 그 자리에 팝업을 띄운다.
            center.removeDeliveredNotifications(withIdentifiers: [response.notification.request.identifier])
            await MainActor.run { open(inviteID: invite) }
            return
        }
        guard let id = Self.matchID(from: userInfo) else { return }
        await MainActor.run { open(matchID: id) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let userInfo = notification.request.content.userInfo
        if Self.inviteID(from: userInfo) != nil { await MainActor.run { onInviteArrived?() } }
        let id = Self.matchID(from: userInfo)
        let playingThis = await MainActor.run { id != nil && currentMatchID?() == id }
        return playingThis ? [] : [.banner, .sound]
    }

}

/// APNs 토큰 콜백은 UIKit 델리게이트로만 온다.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = PushRegistration.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushRegistration.shared.didRegister(token: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        PushRegistration.shared.didFailToRegister(error)
    }
}
