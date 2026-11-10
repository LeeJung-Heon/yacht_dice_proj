import XCTest

/// 접근성 트리를 표시 순서대로 모아 이름·중복·상태·조작을 점검한다. 음성 출력 자체를 녹음하는 시험은 아니다.
/// 화면 좌표로 다시 정렬하지 않는다. `audit`은 고른 식별자의 순서와 이름을, `readings`·`assertOrder`는 읽히는 요소 전체에서의 순서를 본다.
final class VoiceOverAuditUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-fakeAccount", "주사위#0042", "-fakeWallet",
                               "-UIPreferredContentSizeCategoryName",
                               large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"] + extra
        app.launch()
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func audit(_ app: XCUIApplication, ids: [String], name: String) {
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"; tree.lifetime = .keepAlways; add(tree)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
        // 평탄한 descendant 쿼리는 묶음의 자식을 뒤로 모은다. 컨테이너를 만나면 자식부터 훑는다.
        func walk(_ item: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
            [item] + item.children.flatMap(walk)
        }
        guard let root = try? app.snapshot() else { return XCTFail("접근성 트리를 읽지 못했다") }
        let selected = walk(root).filter { ids.contains($0.identifier) }
        XCTAssertEqual(selected.map(\.identifier), ids, "제목·내용·동작 순서로 한 번씩 읽혀야 한다")
        for item in selected {
            XCTAssertFalse(item.label.isEmpty, item.identifier)
            XCTAssertNotEqual(item.label, item.identifier)
            XCTAssertNil(item.label.range(of: "[A-Za-z]", options: .regularExpression), item.label)
        }
    }

    @MainActor
    func test_대기실에서_추방되면_제목과_금액과_확인을_순서대로_읽는다() {
        let app = launch(["-fakeRoom", "guest", "-fakeRoomNotice"])
        XCTAssertTrue(app.buttons["room.notice.ok"].waitForExistence(timeout: 12))
        audit(app, ids: ["room.notice.title", "room.notice.room", "room.notice.required", "room.notice.balance", "room.notice.ok"],
              name: "p22-room-notice-voiceover")
        XCTAssertFalse(element(app, "room.title").exists)
        app.buttons["room.notice.ok"].tap()
        XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 5))
    }

    @MainActor
    func test_여럿_손_고르기는_제목_상태_좌석_단추_순서로_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeMultiOpening", "4", "throwing"], large: large)
            XCTAssertTrue(app.buttons["multi.hand.rock"].waitForExistence(timeout: 8))
            // 큰 글자의 압축 배치는 제목을 그리지 않지만 VoiceOver는 제목부터 읽는다.
            audit(app, ids: ["multi.title", "multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0",
                             "multi.hands.title", "multi.hand.rock", "multi.hand.scissors", "multi.hand.paper"],
                  name: "voiceover-multi" + (large ? "-ax5" : ""))
            XCTAssertEqual(app.buttons["multi.hand.rock"].label, "바위")
            XCTAssertEqual(app.buttons["multi.hand.scissors"].label, "가위")
            XCTAssertEqual(app.buttons["multi.hand.paper"].label, "보")
            XCTAssertEqual(element(app, "multi.seat.0").label, "나#0001, 고른다")
            XCTAssertEqual(element(app, "multi.seat.1").label, "주사위#0042, 냈다")
            app.buttons["multi.hand.paper"].tap()
            XCTAssertEqual(element(app, "multi.message").label, "모두의 손을 함께 펼친다")
            XCTAssertEqual(element(app, "multi.seat.0").label, "나#0001, 보")
            XCTAssertFalse(app.buttons["multi.hand.paper"].exists)
            app.terminate()
        }
    }

    @MainActor
    func test_다시_내기_좁혀짐_방향과_확정_순서를_읽는다() {
        for (count, phase, message) in [(3, "redo", "모두 같은 손이라 다시 낸다"),
                                       (4, "redo", "세 손이 다 나와 다시 낸다"),
                                       (4, "narrowed", "이긴 사람끼리 다시 낸다")] {
            let app = launch(["-fakeMultiOpening", String(count), phase])
            XCTAssertTrue(element(app, "multi.message").waitForExistence(timeout: 8))
            XCTAssertEqual(element(app, "multi.message").label, message)
            if phase == "narrowed" {
                XCTAssertTrue(element(app, "multi.seat.0").label.contains("이겼다"))
                XCTAssertTrue(element(app, "multi.seat.2").label.contains("빠졌다"))
            }
            audit(app, ids: ["multi.title", "multi.message"], name: "voiceover-\(phase)-\(count)")
            app.terminate()
        }
        let app = launch(["-fakeMultiOpening", "4", "direction"], large: true)
        XCTAssertTrue(app.buttons["multi.direction.clockwise"].waitForExistence(timeout: 8))
        audit(app, ids: ["multi.title", "multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0",
                         "multi.direction.clockwise", "multi.direction.counterclockwise"], name: "voiceover-direction-ax5")
        XCTAssertEqual(app.buttons["multi.direction.counterclockwise"].label,
                       "반시계 방향, 첫 번째 나#0001, 두 번째 컴퓨터 (보통), 세 번째 상대#0007, 네 번째 주사위#0042")
        app.buttons["multi.direction.counterclockwise"].tap()
        XCTAssertTrue(element(app, "multi.order").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "multi.order").label,
                       "차례 순서, 첫 번째 나#0001, 두 번째 컴퓨터 (보통), 세 번째 상대#0007, 네 번째 주사위#0042")
        audit(app, ids: ["multi.title", "multi.message", "multi.seat.2", "multi.seat.1", "multi.seat.3", "multi.seat.0", "multi.order"],
              name: "voiceover-order-ax5")
    }

    @MainActor
    func test_순위는_제목_순위줄_복귀_순서로_빠짐과_돈을_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeGroupResult", "4"], large: large)
            XCTAssertTrue(app.buttons["group.result.return"].waitForExistence(timeout: 8))
            audit(app, ids: ["group.result.title", "group.result.row.0", "group.result.row.1", "group.result.row.3",
                             "group.result.row.2", "group.result.return"], name: "voiceover-result" + (large ? "-ax5" : ""))
            XCTAssertEqual(element(app, "group.result.row.0").label, "1등, 나#0001, 312점, 3만 원 받음")
            XCTAssertEqual(element(app, "group.result.row.2").label, "4등, 상대#0007, 빠짐, 1만 원 잃음")
            XCTAssertTrue(element(app, "group.result.row.3").label.contains("돈 없음"))
            app.buttons["group.result.return"].tap()
            XCTAssertTrue(app.staticTexts["대기실로 돌아왔다"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_명패는_현재_차례와_빠짐을_읽고_점수판을_고른다() {
        for large in [false, true] {
            let app = launch(["-fakeGroupStrip", "4"], large: large)
            XCTAssertTrue(app.buttons["players.seat.0"].waitForExistence(timeout: 8))
            audit(app, ids: ["players.seat.0", "players.seat.1", "players.seat.2", "players.seat.3", "group.scoreboard.hint"],
                  name: "voiceover-strip" + (large ? "-ax5" : ""))
            XCTAssertTrue(app.buttons["players.seat.0"].label.contains("현재 차례"))
            XCTAssertTrue(app.buttons["players.seat.2"].label.contains("빠짐"))
            app.buttons["players.seat.2"].tap()
            XCTAssertTrue(app.staticTexts["상대#0007 점수판을 본다"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_큰_글자_명패도_접속과_자리_비움_시간을_읽는다() {
        for large in [true, false] {
            let app = launch(["-fakeGroupMatch", "presence"], large: large)
            let away = element(app, "clock.away.1")
            XCTAssertTrue(app.buttons["players.seat.1"].waitForExistence(timeout: 8))
            XCTAssertTrue(away.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["players.seat.1"].label.contains("자리 비움"))
            XCTAssertTrue(app.buttons["players.seat.2"].label.contains("접속 중"))
            XCTAssertEqual(away.label, "주사위#0042, 자리 비움 남은 시간")
            XCTAssertTrue((away.value as? String)?.hasSuffix("초") == true)
            XCTAssertTrue(app.buttons["players.seat.1"].frame.contains(away.frame))
            let money = element(app, "seat.money.1")
            XCTAssertTrue(app.buttons["players.seat.1"].frame.contains(money.frame), "자리비움 시계가 있어도 보유금은 명패 안에 있어야 한다")
            XCTAssertFalse(away.frame.intersects(money.frame))
            audit(app, ids: ["players.seat.0", "players.seat.1", "clock.away.1", "players.seat.2", "players.seat.3"],
                  name: "voiceover-presence" + (large ? "-ax5" : ""))
            app.terminate()
        }
    }

    @MainActor
    func test_실제_판의_결과도_내용_뒤에_복귀를_읽는다() {
        let group = launch(["-fakeGroupMatch", "result", "-fakeMatchMoney", "loss"])
        XCTAssertTrue(group.buttons["group.result.return"].waitForExistence(timeout: 10))
        audit(group, ids: ["group.result.title", "group.result.row.0", "group.result.row.1", "group.result.row.3", "group.result.row.2", "group.result.return"],
              name: "voiceover-game-over-group")
        group.terminate()
        let classic = launch(["-fakeOnlineClock", "yacht", "-fakeClockScenario", "timeout", "-fakeMatchMoney", "loss"])
        XCTAssertTrue(classic.buttons["result.menu"].waitForExistence(timeout: 20))
        audit(classic, ids: ["result.title", "result.reason", "result.money", "result.rank.0", "result.rank.1", "result.menu"],
              name: "voiceover-game-over-classic")
        XCTAssertEqual(element(classic, "result.title").label, "패배")
        XCTAssertEqual(classic.buttons["result.menu"].label, "메뉴로")
    }

    @MainActor
    func test_지갑은_잔액_날짜_내역을_한_줄씩_읽는다() {
        for large in [false, true] {
            let app = launch([], large: large)
            XCTAssertTrue(app.buttons["hub.balance"].waitForExistence(timeout: 8))
            app.buttons["hub.balance"].tap()
            XCTAssertTrue(element(app, "wallet.entry.11").waitForExistence(timeout: 5))
            audit(app, ids: ["wallet.available", "wallet.held", "wallet.day.0", "wallet.entry.11", "wallet.entry.10", "wallet.entry.9", "wallet.entry.8"],
                  name: "voiceover-wallet" + (large ? "-ax5" : ""))
            XCTAssertEqual(element(app, "wallet.entry.11").label, "2명과의 판 · 짐, −2만 원 잃음, 잔액 32만 원")
            XCTAssertEqual(element(app, "wallet.entry.8").label, "요트 다이스 승리 · 주사위#0042, +10만 원 받음, 잔액 32만 원")
            app.terminate()
        }
    }

    // MARK: - 로비·대기실·초대·다인 판 덮개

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
