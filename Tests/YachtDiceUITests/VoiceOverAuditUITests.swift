import XCTest

/// 접근성 트리의 순서와 읽는 이름을 확인한다. 화면 좌표로 다시 정렬하지 않는다.
final class VoiceOverAuditUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private struct Reading {
        let id: String
        let label: String
    }

    @MainActor private func readings(_ app: XCUIApplication, _ name: String) throws -> [Reading] {
        let snapshot = try app.snapshot()
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name; screenshot.lifetime = .keepAlways; add(screenshot)
        func walk(_ node: XCUIElementSnapshot) -> [Reading] {
            let types: Set<XCUIElement.ElementType> = [.button, .staticText, .textField, .secureTextField, .switch, .image]
            if types.contains(node.elementType) || (node.elementType == .other && !node.label.isEmpty) {
                return [Reading(id: node.identifier, label: node.label)]
            }
            return node.children.flatMap(walk)
        }
        return walk(snapshot)
    }

    private func assertOrder(_ readings: [Reading], _ ids: [String], file: StaticString = #filePath, line: UInt = #line) {
        let selected = readings.filter { ids.contains($0.id) }
        XCTAssertEqual(selected.map(\.id), ids, selected.map { "\($0.id): \($0.label)" }.joined(separator: "\n"), file: file, line: line)
        for item in selected {
            XCTAssertFalse(item.label.isEmpty || item.label == item.id, item.id, file: file, line: line)
            XCTAssertNotNil(item.label.range(of: "[가-힣]", options: .regularExpression), item.label, file: file, line: line)
        }
    }

    @MainActor private func openLobby(_ app: XCUIApplication) {
        app.openYachtMenu()
        XCTAssertTrue(app.buttons["menu.online"].waitForExistence(timeout: 8)); app.buttons["menu.online"].tap()
        XCTAssertTrue(app.buttons["lobby.create"].waitForExistence(timeout: 8))
    }

    @MainActor
    func test_로비와_방만들기는_제목과_조건을_먼저_읽는다() throws {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.filter.openSeat"].tap()
        let list = try readings(app, "voiceover-lobby")
        assertOrder(list, ["lobby.heading", "lobby.filter.openSeat", "lobby.filter.noPassword", "lobby.filter.affordable",
                           "lobby.room.20000000-0000-4000-8000-000000000001", "lobby.room.20000000-0000-4000-8000-000000000002",
                           "lobby.room.20000000-0000-4000-8000-000000000003", "lobby.room.20000000-0000-4000-8000-000000000004",
                           "lobby.room.20000000-0000-4000-8000-000000000005", "lobby.room.20000000-0000-4000-8000-000000000006", "lobby.create"])
        XCTAssertTrue(app.buttons["lobby.room.20000000-0000-4000-8000-000000000006"].label.contains("꽉 찬 방"))
        XCTAssertTrue(app.buttons["lobby.room.20000000-0000-4000-8000-000000000002"].label.contains("비밀번호 방"))
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.textFields["create.title"].waitForExistence(timeout: 5))
        let create = try readings(app, "voiceover-create")
        assertOrder(create, ["create.heading", "create.title", "create.stake.10000", "create.stake.50000", "create.stake.100000",
                             "create.stake.500000", "create.capacity.2", "create.capacity.3", "create.capacity.4", "create.password.toggle", "create.cancel", "create.submit"])
        XCTAssertFalse(create.contains { $0.id == "lobby.create" }, "팝업 뒤의 로비가 읽힌다")
        XCTAssertEqual(app.buttons["create.stake.10000"].label, "1만 원")
        XCTAssertEqual(app.buttons["create.stake.500000"].label, "50만 원, 잔액 부족")
    }

    @MainActor
    func test_비밀번호는_방_이름과_입력란과_단추_순서로_읽는다() throws {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.room.20000000-0000-4000-8000-000000000002"].tap()
        XCTAssertTrue(app.secureTextFields["password.field"].waitForExistence(timeout: 5))
        let list = try readings(app, "voiceover-password")
        assertOrder(list, ["password.heading", "password.field", "password.cancel", "password.submit"])
        XCTAssertTrue(element(app, "password.heading").label.contains("비밀번호 방"))
        XCTAssertFalse(list.contains { $0.id == "lobby.create" })
    }

    @MainActor
    func test_대기실의_설명은_중복_없이_좌석_동작보다_먼저_읽는다() throws {
        let app = launch(["-fakeRoom", "tournament"])
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
        let list = try readings(app, "voiceover-room")
        assertOrder(list, ["room.title", "room.lock", "room.count", "room.game", "room.tournament", "room.seat.0",
                           "room.seat.1", "room.seat.1.more", "room.seat.2", "room.seat.2.removeBot", "room.seat.3",
                           "room.seat.3.invite", "room.seat.3.bot", "room.leave", "room.stake", "room.start"])
        XCTAssertEqual(element(app, "room.count").label, "3/4명")
        XCTAssertEqual(element(app, "room.seat.0").label.components(separatedBy: "방장").count - 1, 1)
        XCTAssertTrue(app.buttons["room.seat.3.invite"].label.contains("4번 자리"))
        app.buttons["room.seat.1.more"].tap()
        XCTAssertTrue(app.buttons["report.photo"].waitForExistence(timeout: 5))
        assertOrder(try readings(app, "voiceover-safety"), ["report.photo", "report.nickname", "report.other", "block.ask"])
        app.buttons["block.ask"].firstMatch.tap()
        XCTAssertTrue(app.buttons["block.confirm"].waitForExistence(timeout: 5))
        let confirm = try readings(app, "voiceover-block")
        XCTAssertTrue(confirm.contains { $0.label.contains("이 사람을 차단할까?") })
    }

    @MainActor
    func test_초대_검색은_사람을_한번_읽고_누구에게_보내는지_말한다() throws {
        let app = launch(["-fakeRoom", "tournament"])
        XCTAssertTrue(app.buttons["room.seat.3.invite"].waitForExistence(timeout: 8)); app.buttons["room.seat.3.invite"].tap()
        let search = app.textFields["invite.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5)); search.tap(); search.typeText("주사위\n")
        let send = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'invite.hit.' AND identifier ENDSWITH '.send'")).firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        let hitID = String(send.identifier.dropLast(5))
        let list = try readings(app, "voiceover-invite-search")
        assertOrder(list, ["invite.search.heading", "invite.close", "invite.search", hitID, send.identifier])
        XCTAssertFalse(list.contains { $0.label.contains("person.crop") || $0.label == "person.fill" })
        XCTAssertTrue(send.label.contains("주사위#0042"), send.label)
        send.tap()
        XCTAssertTrue(send.label.contains("보냄"))
    }

    @MainActor
    func test_받은_초대는_방_정보_다음에_거절과_수락을_읽는다() throws {
        let app = launch(["-fakeLobby", "-fakeInvite"])
        XCTAssertTrue(app.buttons["hub.invites"].waitForExistence(timeout: 8)); app.buttons["hub.invites"].tap()
        XCTAssertTrue(element(app, "invite.popup").waitForExistence(timeout: 5))
        let list = try readings(app, "voiceover-invite")
        assertOrder(list, ["invite.popup", "invite.decline", "invite.accept"])
        XCTAssertTrue(element(app, "invite.popup").label.contains("판돈 10만 원"))
        XCTAssertFalse(list.contains { $0.id == "hub.invites" })
    }

    @MainActor
    func test_나가기_팝업은_결과를_먼저_읽고_배경을_읽지_않는다() throws {
        let app = launch(["-fakeGroupOverlay", "leave", "-groupOverlayHold"])
        XCTAssertTrue(element(app, "group.leave.popup").waitForExistence(timeout: 8))
        let list = try readings(app, "voiceover-leave")
        assertOrder(list, ["group.leave.popup", "group.leave.confirm", "group.leave.stay"])
        XCTAssertFalse(list.contains { $0.id == "group.fixture.menu" })
        XCTAssertFalse(element(app, "group.leave.popup").label.contains("🪙"))
    }

    @MainActor
    func test_빠짐_까닭과_차례는_장식_없이_한번_읽는다() throws {
        let cases = [("drop-left", "주사위#0042가 나가 빠졌다"), ("drop-timeout", "주사위#0042가 시간을 넘겨 빠졌다"),
                     ("drop-away", "주사위#0042가 자리를 오래 비워 빠졌다"), ("drop-deleted", "주사위#0042가 계정을 지워 빠졌다"),
                     ("turn-me", "내 차례"), ("turn-other", "주사위#0042 차례"), ("turn-bot", "컴퓨터 (보통) 차례")]
        for (scenario, message) in cases {
            let app = launch(["-fakeGroupOverlay", scenario, "-groupOverlayHold"])
            let id = scenario.hasPrefix("drop") ? "group.drop.toast" : "group.turn.banner"
            XCTAssertTrue(element(app, id).waitForExistence(timeout: 8))
            let list = try readings(app, "voiceover-\(scenario)")
            XCTAssertEqual(list.filter { $0.label == message }.count, 1)
            XCTAssertEqual(element(app, id).label, message)
            app.terminate()
        }
    }
}
