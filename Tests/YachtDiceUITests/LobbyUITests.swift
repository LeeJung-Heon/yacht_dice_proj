import XCTest

/// P18a 로비·대기실·초대. 고정 백엔드(`-fakeLobby`, `-fakeRoom`, `-fakeInvite`)로 화면 흐름을 본다.
final class LobbyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String], large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-resetMatch", "-noPush", "-noGameCenter", "-openingNoTimeout", "-openingComputerHand", "scissors",
                               "-fakeAccount", "주사위#0042", "-fakeWallet"] + extra
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch()
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func onScreen(_ app: XCUIApplication, _ e: XCUIElement) -> Bool {
        app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(e.frame)
    }

    @MainActor private func openLobby(_ app: XCUIApplication, game: String = "yacht") {
        if game == "yacht" { app.openYachtMenu() } else {
            let tile = app.buttons["hub.\(game)"]
            if game == "matgo" {
                XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 8))
                reveal(app, tile)
            } else {
                XCTAssertTrue(tile.waitForExistence(timeout: 8))
                if !tile.isHittable { app.swipeUp() }
            }
            tile.tap()
        }
        let online = app.buttons[game == "yacht" ? "menu.online" : "menu.\(game).online"]
        if game == "matgo" { reveal(app, online) }
        XCTAssertTrue(online.waitForExistence(timeout: 8)); online.tap()
        XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 8))
    }

    @MainActor
    func test_활쏘기_방_사로를_고르고_컴퓨터_판을_연다() {
        let app = launch(["-fakeLobby", "-archery.venue", "forest"])
        openLobby(app, game: "archery")
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[0])"].label.contains("해 질 녘"))
        capture(app, "archery-room-lobby")
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.archeryVenue.forest"].isSelected)
        app.buttons["create.archeryVenue.dusk"].tap()
        capture(app, "archery-room-create")
        let submit = app.buttons["create.submit"]
        reveal(app, submit); submit.tap()
        let venue = element(app, "room.archeryVenue")
        XCTAssertTrue(venue.waitForExistence(timeout: 8))
        XCTAssertEqual(venue.label, "해 질 녘")
        capture(app, "archery-room-waiting")
        app.buttons["room.seat.1.bot"].tap()
        app.buttons["room.bot.normal"].tap()
        app.buttons["room.start"].tap()
        app.finishOpening(local: false)
        XCTAssertTrue(app.otherElements["archery.field"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.otherElements["archery.field"].value as? String, "dusk")
        capture(app, "archery-room-field")
    }

    @MainActor
    func test_돈이_모자라면_방_만들기에서_필요한_돈을_읽는다() {
        let app = launch(["-fakeLobby", "-fakeWalletBalance", "5000"])
        openLobby(app, game: "matgo")
        app.buttons["lobby.create"].tap()
        let shortfall = element(app, "createRoom.shortfall")
        XCTAssertTrue(shortfall.waitForExistence(timeout: 5))
        XCTAssertTrue(shortfall.label.contains("필요한 돈") && shortfall.label.contains("10만 원"), shortfall.label)
        XCTAssertFalse(app.buttons["create.submit"].isEnabled)
        capture(app, "p22-create-shortfall")
    }

    @MainActor
    func test_추방_팝업에서_두_금액을_읽고_확인으로_닫는다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-fakeRoomNotice"], large: large)
            app.openYachtMenu()
            app.buttons["menu.online"].tap()
            let title = element(app, "room.notice.title")
            XCTAssertTrue(title.waitForExistence(timeout: 8))
            XCTAssertEqual(title.label, "방에서 나왔다")
            XCTAssertTrue(element(app, "room.notice.required").label.contains("10만 원"))
            XCTAssertTrue(element(app, "room.notice.balance").label.contains("3만 5천 원"))
            XCTAssertTrue(element(app, "room.notice.room").label.contains("맞고"))
            let ok = app.buttons["room.notice.ok"]
            reveal(app, ok)
            XCTAssertTrue(ok.isHittable)
            capture(app, "p22-room-notice" + (large ? "-ax5" : "-l"))
            ok.tap()
            XCTAssertFalse(title.exists)
            XCTAssertTrue(element(app, "lobby.heading").exists)
            app.terminate()
        }
    }

    @MainActor
    func test_맞고_온라인_카드가_맞고_로비를_연다() {
        let app = launch(["-fakeLobby"])
        openLobby(app, game: "matgo")
        XCTAssertTrue(app.buttons["lobby.create"].exists)
        capture(app, "matgo-online-lobby-entry-l")
    }

    @MainActor
    func test_뱀주사위_온라인_메뉴에서_여섯_맵을_고르고_단계_없이_컴퓨터를_앉힌다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-snakesFixture", "menu"], large: large)
            let online = app.buttons["menu.snakes.online"]
            XCTAssertTrue(online.waitForExistence(timeout: 5))
            reveal(app, online); online.tap()
            XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 8))
            let card = app.buttons["lobby.room.\(Self.roomIDs[0])"]
            XCTAssertTrue(card.label.contains("구름 정글짐"), card.label)
            capture(app, "snakes-online-lobby-\(large ? "ax5" : "l")")
            let create = app.buttons["lobby.create"]
            reveal(app, create); create.tap()
            let gym = app.buttons["create.snakesMap.gym"]
            XCTAssertTrue(gym.waitForExistence(timeout: 5))
            XCTAssertTrue(gym.isSelected)
            capture(app, "snakes-online-create-top-\(large ? "ax5" : "l")")
            for map in ["gym", "ice", "pool", "workshop", "moon", "random"] {
                let chip = app.buttons["create.snakesMap.\(map)"]
                reveal(app, chip)
                XCTAssertTrue(onScreen(app, chip), map)
                chip.tap(); XCTAssertTrue(chip.isSelected)
                if map == "pool" { capture(app, "snakes-online-create-maps-\(large ? "ax5" : "l")") }
            }
            capture(app, "snakes-online-create-\(large ? "ax5" : "l")")
            let submit = app.buttons["create.submit"]
            reveal(app, submit); submit.tap()
            let map = element(app, "room.snakesMap")
            XCTAssertTrue(map.waitForExistence(timeout: 8))
            XCTAssertEqual(map.label, "무작위")
            XCTAssertTrue(onScreen(app, map))
            XCTAssertFalse(map.frame.intersects(app.buttons["room.start"].frame))
            capture(app, "snakes-online-room-\(large ? "ax5" : "l")")
            let bot = app.buttons["room.seat.1.bot"]
            reveal(app, bot); bot.tap()
            let remove = app.buttons["room.seat.1.removeBot"]
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["room.bot.normal"].exists)
            let seat = element(app, "room.seat.1")
            XCTAssertTrue(seat.label.contains("컴퓨터"))
            XCTAssertFalse(seat.label.contains("보통"))
            capture(app, "snakes-online-room-bot-\(large ? "ax5" : "l")")
            app.terminate()
        }
    }

    @MainActor
    func test_사과_방은_맵과_사로가_없고_대기실에_컴퓨터_버튼이_없다() {
        let app = launch(["-fakeLobby"])
        let tile = app.buttons["hub.apple"]
        XCTAssertTrue(app.buttons["hub.yacht"].waitForExistence(timeout: 10))
        for _ in 0..<8 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        tile.tap()
        let online = app.buttons["menu.apple.online"]
        XCTAssertTrue(online.waitForExistence(timeout: 5))
        reveal(app, online); online.tap()
        XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 8))
        capture(app, "apple-online-lobby")
        app.buttons["lobby.create"].tap()
        let three = app.buttons["create.capacity.3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["create.capacity.2"].exists && app.buttons["create.capacity.4"].exists)
        XCTAssertFalse(app.buttons["create.snakesMap.gym"].exists)
        XCTAssertFalse(app.buttons["create.archeryVenue.forest"].exists)
        three.tap()
        capture(app, "apple-online-create")
        let submit = app.buttons["create.submit"]
        reveal(app, submit); submit.tap()
        XCTAssertTrue(element(app, "room.count").waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "room.count").label, "1/3명")
        XCTAssertFalse(element(app, "room.tournament").exists)
        XCTAssertFalse(element(app, "room.snakesMap").exists)
        XCTAssertFalse(element(app, "room.archeryVenue").exists)
        for index in 1..<3 {
            XCTAssertTrue(app.buttons["room.seat.\(index).invite"].exists)
            XCTAssertFalse(app.buttons["room.seat.\(index).bot"].exists)
        }
        capture(app, "apple-online-room")
    }

    @MainActor
    func test_뱀주사위_초대는_맵_이름과_무작위를_읽는다() {
        for large in [false, true] {
            for (scene, title) in [("invite", "얼음 골짜기"), ("invite-random", "무작위")] {
                let app = launch(["-snakesFixture", scene], large: large)
                let popup = element(app, "invite.popup")
                XCTAssertTrue(popup.waitForExistence(timeout: 8))
                XCTAssertTrue(popup.label.contains(title), popup.label)
                let accept = app.buttons["invite.accept"]
                reveal(app, accept)
                XCTAssertTrue(onScreen(app, accept))
                XCTAssertFalse(accept.frame.intersects(app.buttons["invite.decline"].frame))
                capture(app, "snakes-online-\(scene)-\(large ? "ax5" : "l")")
                accept.tap()
                XCTAssertEqual(element(app, "snakes.fixture.choice").value as? String, "accept")
                app.terminate()
            }
        }
    }

    @MainActor
    func test_섯다_메뉴에서_로비_만들기_대기실의_판돈과_최대를_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-seotdaFixture", "menu"], large: large)
            XCTAssertTrue(app.buttons["menu.seotda.bot"].waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["seotda.menu.level.normal"].exists)
            let online = app.buttons["menu.seotda.online"]
            reveal(app, online)
            XCTAssertTrue(online.waitForExistence(timeout: 5)); online.tap()
            XCTAssertTrue(element(app, "lobby.heading").waitForExistence(timeout: 8))
            let card = app.buttons["lobby.room.\(Self.roomIDs[2])"]
            reveal(app, card)
            XCTAssertTrue(card.label.contains("판돈 1만 원, 최대 50만 원"), card.label)
            capture(app, "seotda-online-lobby" + (large ? "-AX5" : "-L"))
            let create = app.buttons["lobby.create"]
            reveal(app, create); create.tap()
            XCTAssertTrue(app.buttons["create.stake.10000"].waitForExistence(timeout: 5))
            for (amount, maximum) in [(10000, "50만 원"), (20000, "100만 원"), (50000, "250만 원"), (100000, "500만 원")] {
                let chip = app.buttons["create.stake.\(amount)"]
                reveal(app, chip)
                XCTAssertTrue(chip.label.contains("최대 \(maximum)"), chip.label)
                XCTAssertEqual(chip.isEnabled, amount <= 20000)
            }
            let first = app.buttons["create.stake.10000"]
            reveal(app, first); first.tap()
            capture(app, "seotda-online-create" + (large ? "-AX5" : "-L"))
            let submit = app.buttons["create.submit"]
            reveal(app, submit); submit.tap()
            let stake = app.buttons["room.stake"]
            XCTAssertTrue(stake.waitForExistence(timeout: 8))
            XCTAssertEqual(stake.label, "판돈 1만 원, 최대 50만 원")
            XCTAssertTrue(onScreen(app, stake))
            XCTAssertFalse(stake.frame.intersects(app.buttons["room.start"].frame))
            capture(app, "seotda-online-room" + (large ? "-AX5" : "-L"))
            stake.tap()
            let next = app.buttons["room.stake.chip.20000"]
            reveal(app, next)
            XCTAssertEqual(next.label, "판돈 2만 원, 최대 100만 원")
            capture(app, "seotda-online-stakes" + (large ? "-AX5" : "-L"))
            next.tap()
            wait(for: [expectation(for: NSPredicate(format: "label == %@", "판돈 2만 원, 최대 100만 원"), evaluatedWith: stake)], timeout: 5)
            app.terminate()
        }
    }

    @MainActor
    func test_섯다_초대의_판돈과_최대를_읽고_잔액으로_수락을_막는다() {
        for large in [false, true] {
            for short in [false, true] {
                let app = launch(["-seotdaFixture", short ? "invite-short" : "invite"], large: large)
                let popup = element(app, "invite.popup")
                XCTAssertTrue(popup.waitForExistence(timeout: 8))
                XCTAssertTrue(popup.label.contains("섯다, 1/2명, 판돈 1만 원, 최대 50만 원"), popup.label)
                let accept = app.buttons["invite.accept"]
                reveal(app, accept)
                XCTAssertEqual(accept.isEnabled, !short)
                XCTAssertTrue(onScreen(app, accept))
                capture(app, "seotda-online-invite" + (large ? "-AX5" : "-L") + (short ? "-short" : ""))
                if !short {
                    accept.tap()
                    XCTAssertEqual(element(app, "seotda.fixture.choice").value as? String, "accept")
                }
                app.terminate()
            }
        }
    }

    private static let roomIDs = (1...6).map { String(format: "20000000-0000-4000-8000-%012d", $0).lowercased() }

    @MainActor private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let containing = target.exists ? app.scrollViews.containing(.any, identifier: target.identifier).firstMatch : app.scrollViews.firstMatch
        let scroll = containing.exists ? containing : app.scrollViews.firstMatch
        if !scroll.exists { XCTAssertTrue(target.isHittable); return }
        for _ in 0..<12 {
            if target.exists && target.isHittable && scroll.frame.insetBy(dx: 0, dy: 5).contains(target.frame) { return }
            let upward = !target.exists || target.frame.midY > scroll.frame.midY
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.78 : 0.22))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.35 : 0.65))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(target.exists && target.isHittable, "스크롤해도 대상을 누를 수 없다")
    }

    @MainActor
    func test_맞고_로비의_열림_비밀번호_꽉참_상태와_두_금액을_담는다() {
        for narrow in [false, true] {
            for large in [false, true] {
                let suffix = (large ? "-ax5" : "-l") + (narrow ? "-375pt" : "")
                let app = launch(["-fakeLobby"] + (narrow ? ["-matgoOnlineNarrow"] : []), large: large)
                openLobby(app, game: "matgo")
                app.buttons["lobby.filter.openSeat"].tap()
                for (index, state, amount) in [(0, "open", "점당 5,000원, 최대 50만 원"),
                                               (1, "locked", "점당 1만 원, 최대 100만 원"),
                                               (5, "full", "점당 1만 원, 최대 100만 원")] {
                    let card = app.buttons["lobby.room.\(Self.roomIDs[index])"]
                    // 방은 위에서 아래 순서로 찾는다. 지연 생성되는 상자가 사라져도 스크롤 대상은 유지한다.
                    let scroll = app.scrollViews.firstMatch
                    let visible = app.windows.firstMatch.frame.insetBy(dx: 0, dy: 100)
                    for _ in 0..<12 {
                        if card.exists && !card.frame.isEmpty && visible.contains(card.frame) { break }
                        scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                            .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)),
                                   withVelocity: .slow, thenHoldForDuration: 0.1)
                    }
                    XCTAssertTrue(card.exists)
                    XCTAssertTrue(onScreen(app, card), "\(state): \(card.frame)")
                    XCTAssertTrue(card.label.contains(amount), card.label)
                    XCTAssertEqual(card.isEnabled, state != "full")
                    if state == "locked" { XCTAssertTrue(card.label.contains("비밀번호 방")) }
                    if state == "full" { XCTAssertTrue(card.label.contains("꽉 찬 방")) }
                    capture(app, "matgo-polish-room-\(state)" + suffix)
                }
                app.terminate()
            }
        }
    }

    @MainActor
    func test_맞고_로비_만들기_대기실의_점당_표시가_큰_글자와_375pt에서도_보인다() {
        for size in ["default", "375pt", "17e"] {
            let sizeArguments = size == "17e" ? ["-matgo17e"] : size == "375pt" ? ["-matgoOnlineNarrow"] : []
            for large in [false, true] {
                let suffix = (large ? "-ax5" : "-l") + (size == "default" ? "" : size == "17e" ? "-17e-390x844" : "-375pt")
                let app = launch(["-fakeLobby", "-fakeWalletBalance", "1200000"] + sizeArguments, large: large)
                openLobby(app, game: "matgo")
                let room = app.buttons["lobby.room.\(Self.roomIDs[0])"]
                XCTAssertTrue(room.waitForExistence(timeout: 5))
                reveal(app, room)
                XCTAssertTrue(room.label.contains("점당 5,000원, 최대 50만 원"), room.label)
                capture(app, "matgo-online-lobby" + suffix)
                app.buttons["lobby.create"].tap()
                XCTAssertTrue(app.textFields["create.title"].waitForExistence(timeout: 5))
                capture(app, "matgo-online-create" + suffix)
                let first = app.buttons["create.stake.1000"]
                reveal(app, first); first.tap()
                XCTAssertTrue(first.isSelected)
                let last = app.buttons["create.stake.50000"]
                reveal(app, last)
                XCTAssertFalse(last.isEnabled)
                XCTAssertTrue(last.label.contains("최대 500만 원"))
                capture(app, "matgo-online-create-chips" + suffix)
                let submit = app.buttons["create.submit"]
                reveal(app, submit); submit.tap()
                let stake = app.buttons["room.stake"]
                XCTAssertTrue(stake.waitForExistence(timeout: 8))
                XCTAssertEqual(stake.label, "점당 1,000원, 최대 10만 원")
                XCTAssertTrue(onScreen(app, stake) && stake.isHittable)
                if large {
                    XCTAssertLessThanOrEqual(stake.frame.maxY, app.buttons["room.start"].frame.minY)
                }
                capture(app, "matgo-online-room" + suffix)
                stake.tap()
                let next = app.buttons["room.stake.chip.5000"]
                reveal(app, next)
                XCTAssertTrue(next.label.contains("최대 50만 원"))
                capture(app, "matgo-online-room-stakes" + suffix)
                next.tap()
                wait(for: [expectation(for: NSPredicate(format: "label == %@", "점당 5,000원, 최대 50만 원"), evaluatedWith: stake)], timeout: 5)
                app.terminate()
            }
        }
    }

    @MainActor
    func test_맞고_초대의_점당과_최대를_읽고_최소_잔액으로_수락을_막는다() {
        for size in ["default", "375pt", "17e"] {
            let sizeArguments = size == "17e" ? ["-matgo17e"] : size == "375pt" ? ["-matgoOnlineNarrow"] : []
            for large in [false, true] {
                let suffix = (large ? "-ax5" : "-l") + (size == "default" ? "" : size == "17e" ? "-17e-390x844" : "-375pt")
                let app = launch(["-fakeInvite", "matgo"] + sizeArguments, large: large)
                let icon = app.buttons["hub.invites"]
                XCTAssertTrue(icon.waitForExistence(timeout: 10))
                wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
                icon.tap()
                let popup = element(app, "invite.popup")
                XCTAssertTrue(popup.waitForExistence(timeout: 5))
                XCTAssertTrue(popup.label.contains("맞고") && popup.label.contains("점당 1,000원, 최대 10만 원"), popup.label)
                capture(app, "matgo-online-invite" + suffix)
                let accept = app.buttons["invite.accept"]
                reveal(app, accept)
                XCTAssertTrue(accept.isEnabled && onScreen(app, accept))
                capture(app, "matgo-online-invite-actions" + suffix)
                accept.tap()
                let stake = app.buttons["room.stake"]
                XCTAssertTrue(stake.waitForExistence(timeout: 8))
                XCTAssertEqual(stake.label, "점당 1,000원, 최대 10만 원")
                XCTAssertTrue(app.buttons["room.ready"].exists)
                app.terminate()
            }
        }
        let app = launch(["-fakeInvite", "matgo-big"])
        let icon = app.buttons["hub.invites"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
        icon.tap()
        XCTAssertTrue(app.buttons["invite.accept"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["invite.accept"].isEnabled)
        XCTAssertTrue(element(app, "invite.short").exists)
    }

    @MainActor
    func test_맞고는_점당_네_금액과_최대를_보이고_최소_잔액으로_선택을_막는다() {
        let app = launch(["-fakeLobby", "-fakeWalletBalance", "1200000"])
        openLobby(app, game: "matgo")
        app.buttons["lobby.create"].tap()
        let first = app.buttons["create.stake.1000"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        for (amount, maximum) in [(1000, "10만 원"), (5000, "50만 원"), (10000, "100만 원"), (50000, "500만 원")] {
            let chip = app.buttons["create.stake.\(amount)"]
            XCTAssertTrue(chip.exists)
            XCTAssertTrue(chip.label.contains("점당") && chip.label.contains("최대 \(maximum)"), chip.label)
            XCTAssertEqual(chip.isEnabled, amount != 50000)
        }
        XCTAssertFalse(app.buttons["create.stake.100000"].exists)
        XCTAssertTrue(app.buttons["create.stake.50000"].label.contains("잔액 부족"))
    }

    @MainActor
    func test_로비는_방을_두_줄_세_칸으로_보이고_테두리_색으로_상태를_가른다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.filter.openSeat"].tap() // 기본으로 켜진 빈자리 필터를 꺼 꽉 찬 방도 보이게 한다
        let first = app.buttons["lobby.room.\(Self.roomIDs[0])"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("한 판만 하실 분") && first.label.contains("1/2명") && first.label.contains("5만 원"), first.label)
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[1])"].label.contains("비밀번호 방"))
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[5])"].label.contains("꽉 찬 방"))
        let second = app.buttons["lobby.room.\(Self.roomIDs[1])"], third = app.buttons["lobby.room.\(Self.roomIDs[2])"]
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 2, "한 줄에 두 칸이 아니다")
        XCTAssertGreaterThan(third.frame.minY, first.frame.maxY - 1)
        capture(app, "lobby")
    }

    @MainActor
    func test_필터_아이콘을_켜면_조건대로_걸러진다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        let full = app.buttons["lobby.room.\(Self.roomIDs[5])"]
        XCTAssertFalse(full.waitForExistence(timeout: 2), "빈자리 필터가 켜져 있는데 꽉 찬 방이 보인다")
        app.buttons["lobby.filter.noPassword"].tap()
        XCTAssertFalse(app.buttons["lobby.room.\(Self.roomIDs[1])"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["lobby.filter.noPassword"].isSelected)
        app.buttons["lobby.filter.affordable"].tap()
        XCTAssertFalse(app.buttons["lobby.room.\(Self.roomIDs[3])"].waitForExistence(timeout: 2), "잔액 32만 원으로 50만 원 방이 보인다")
        XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[0])"].exists)
    }

    @MainActor
    func test_방_만들기_팝업으로_제목_판돈_비밀번호를_정해_방을_만든다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        let title = app.textFields["create.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap(); title.typeText(" 하자\n")
        app.buttons["create.stake.50000"].tap()
        XCTAssertTrue(app.buttons["create.capacity.2"].exists)
        // 토글은 줄 전체를 차지하므로 오른쪽의 스위치 자리를 누른다.
        app.switches["create.password.toggle"].coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let pw = app.secureTextFields["create.password"]
        XCTAssertTrue(pw.waitForExistence(timeout: 3)); pw.tap(); pw.typeText("1234")
        capture(app, "create")
        app.buttons["create.submit"].tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
    }

    @MainActor
    func test_비밀번호_방은_입력_팝업이_뜨고_틀리면_알린다() {
        let app = launch(["-fakeLobby"])
        @MainActor func submitPassword() {
            // 숫자 키보드의 입력 완료를 눌러 팝업 위치가 돌아온 뒤 확인한다.
            let done = app.buttons["password.done"]
            XCTAssertTrue(done.waitForExistence(timeout: 3))
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
            let button = app.buttons["password.submit"]
            XCTAssertTrue(button.waitForHittable(timeout: 5))
            button.tap()
        }
        openLobby(app)
        app.buttons["lobby.room.\(Self.roomIDs[1])"].tap()
        let field = app.secureTextFields["password.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("0000")
        submitPassword()
        XCTAssertTrue(app.staticTexts["비밀번호가 맞지 않다"].waitForExistence(timeout: 5))
        field.tap(); field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "1234")
        submitPassword()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
    }

    @MainActor
    func test_가장_큰_글자에서_로비와_팝업이_화면_안에_있다() {
        let app = launch(["-fakeLobby"], large: true)
        openLobby(app)
        let create = app.buttons["lobby.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        reveal(app, create)
        XCTAssertTrue(onScreen(app, create))
        capture(app, "lobby-ax5")
        create.tap()
        let submit = app.buttons["create.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        reveal(app, submit)
        XCTAssertTrue(onScreen(app, submit), "\(submit.frame)")
        capture(app, "create-ax5")
    }

    @MainActor
    func test_로비_팝업이_열리면_툴바를_누를_수_없고_닫으면_돌아온다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        let back = app.buttons["lobby.back"]
        XCTAssertTrue(back.isHittable)
        XCTAssertFalse(app.buttons["lobby.code"].exists, "로비에는 코드 단추를 두지 않는다")
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(back.isHittable, "방 만들기 뒤의 뒤로 단추가 눌린다")
        capture(app, "create-modal-toolbar")
        app.buttons["create.cancel"].tap()
        XCTAssertTrue(back.waitForHittable(timeout: 5))
        app.buttons["lobby.room.\(Self.roomIDs[1])"].tap()
        XCTAssertTrue(app.buttons["password.cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(back.isHittable, "비밀번호 팝업 뒤의 뒤로 단추가 눌린다")
        capture(app, "password-modal-toolbar")
        app.buttons["password.cancel"].tap()
        XCTAssertTrue(back.waitForHittable(timeout: 5))
    }

    @MainActor
    func test_대기실의_상대_더보기로_신고하고_차단한다() {
        for large in [false, true] {
            let app = launch(["-fakeRoom", "host"], large: large)
            let more = app.buttons["room.seat.1.more"]
            XCTAssertTrue(more.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["room.seat.0.more"].exists)
            if !more.isHittable { app.swipeUp() }
            XCTAssertTrue(onScreen(app, more))
            capture(app, large ? "room-safety-ax5" : "room-safety")
            for kind in ["photo", "nickname", "other"] {
                more.tap()
                for id in ["report.photo", "report.nickname", "report.other", "block.ask"] {
                    XCTAssertTrue(app.buttons[id].firstMatch.waitForExistence(timeout: 3), id)
                }
                capture(app, "room-safety-menu-\(kind)\(large ? "-ax5" : "")")
                app.buttons["report.\(kind)"].firstMatch.tap()
                XCTAssertTrue(app.alerts["신고했다"].waitForExistence(timeout: 5))
                app.alerts["신고했다"].buttons.firstMatch.tap()
            }
            more.tap()
            app.buttons["block.ask"].firstMatch.tap()
            let confirm = app.buttons["block.confirm"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
            XCTAssertTrue(app.alerts["차단했다"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_대기실_상대_좌석의_길게_누르기도_같은_메뉴를_연다() {
        let app = launch(["-fakeRoom", "host4"])
        let seat = element(app, "room.seat.1")
        XCTAssertTrue(seat.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["room.seat.0.more"].exists)
        XCTAssertFalse(app.buttons["room.seat.3.more"].exists)
        seat.press(forDuration: 1)
        for id in ["report.photo", "report.nickname", "report.other", "block.ask"] {
            XCTAssertTrue(app.buttons[id].firstMatch.waitForExistence(timeout: 3), id)
        }
    }

    @MainActor
    func test_대기실_팝업이_열리면_잔액_툴바를_누를_수_없고_닫으면_돌아온다() {
        let app = launch(["-fakeRoom", "tournament"])
        let balance = app.buttons["hub.balance"]
        XCTAssertTrue(balance.waitForHittable(timeout: 8))
        app.buttons["room.stake"].tap()
        let stake = app.buttons["room.stake.chip.50000"]
        XCTAssertTrue(stake.waitForExistence(timeout: 5))
        XCTAssertFalse(balance.isHittable, "판돈 팝업 뒤의 잔액 단추가 눌린다")
        capture(app, "stake-modal-toolbar")
        stake.tap()
        XCTAssertTrue(balance.waitForHittable(timeout: 5))
        app.buttons["room.seat.3.invite"].tap()
        XCTAssertTrue(app.textFields["invite.search"].waitForExistence(timeout: 5))
        XCTAssertFalse(balance.isHittable, "초대 팝업 뒤의 잔액 단추가 눌린다")
        capture(app, "invite-modal-toolbar")
        app.buttons["invite.close"].tap()
        XCTAssertTrue(balance.waitForHittable(timeout: 5))
    }

    // MARK: - 대기실

    @MainActor
    func test_요트_세_명을_고르면_좌석_셋인_방을_만든다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        let three = app.buttons["create.capacity.3"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["create.capacity.2"].isSelected)
        XCTAssertTrue(app.buttons["create.capacity.4"].exists)
        three.tap()
        XCTAssertTrue(three.isSelected)
        XCTAssertFalse(app.buttons["create.capacity.2"].isSelected)
        capture(app, "create-capacity")
        app.buttons["create.submit"].tap()
        XCTAssertTrue(element(app, "room.count").waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "room.count").label, "1/3명")
        for index in 0..<3 { XCTAssertTrue(element(app, "room.seat.\(index)").exists) }
        XCTAssertFalse(element(app, "room.seat.3").exists)
        XCTAssertFalse(element(app, "room.tournament").exists)
        for index in 1..<3 {
            XCTAssertTrue(app.buttons["room.seat.\(index).invite"].isHittable)
            XCTAssertTrue(app.buttons["room.seat.\(index).bot"].isHittable)
        }
    }

    @MainActor
    func test_활쏘기_네_명은_토너먼트_방을_만든다() {
        let app = launch(["-fakeLobby"])
        openLobby(app, game: "archery")
        app.buttons["lobby.create"].tap()
        let four = app.buttons["create.capacity.4"]
        XCTAssertTrue(four.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["create.capacity.3"].exists)
        XCTAssertEqual(four.label, "4명, 토너먼트")
        four.tap()
        capture(app, "create-capacity-tournament")
        app.buttons["create.submit"].tap()
        XCTAssertTrue(element(app, "room.tournament").waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "room.count").label, "1/4명")
    }

    @MainActor
    func test_오목과_알까기는_두_명과_토너먼트만_고른다() {
        for game in ["omok", "alkkagi"] {
            let app = launch(["-fakeLobby"])
            openLobby(app, game: game)
            app.buttons["lobby.create"].tap()
            XCTAssertTrue(app.buttons["create.capacity.4"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["create.capacity.2"].exists)
            XCTAssertFalse(app.buttons["create.capacity.3"].exists)
            XCTAssertEqual(app.buttons["create.capacity.4"].label, "4명, 토너먼트")
            app.terminate()
        }
    }

    @MainActor
    func test_컵퐁은_두_명만_고른다() {
        let app = launch(["-fakeLobby"])
        openLobby(app, game: "cuppong")
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.capacity.2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["create.capacity.2"].isSelected)
        XCTAssertFalse(app.buttons["create.capacity.3"].exists)
        XCTAssertFalse(app.buttons["create.capacity.4"].exists)
    }

    @MainActor
    func test_다인_방의_중간_컴퓨터를_다시_넣어도_다른_좌석이_남는다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.capacity.3"].waitForExistence(timeout: 5))
        app.buttons["create.capacity.3"].tap()
        app.buttons["create.submit"].tap()
        for index in [1, 2] {
            let bot = app.buttons["room.seat.\(index).bot"]
            XCTAssertTrue(bot.waitForExistence(timeout: 8)); bot.tap()
            XCTAssertTrue(app.buttons["보통"].waitForExistence(timeout: 3)); app.buttons["보통"].tap()
            XCTAssertTrue(app.buttons["room.seat.\(index).removeBot"].waitForExistence(timeout: 5))
        }
        app.buttons["room.seat.1.removeBot"].tap()
        let empty = app.buttons["room.seat.1.bot"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5)); empty.tap()
        XCTAssertTrue(app.buttons["어려움"].waitForExistence(timeout: 3)); app.buttons["어려움"].tap()
        XCTAssertTrue(app.buttons["room.seat.1.removeBot"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "room.seat.1").label.contains("컴퓨터 (어려움)"))
        XCTAssertTrue(element(app, "room.seat.2").label.contains("컴퓨터 (보통)"))
        XCTAssertEqual(element(app, "room.count").label, "3/3명")
    }

    @MainActor
    func test_네_좌석과_조건과_아래_단추가_스크롤_없이_보인다() {
        let app = launch(["-fakeRoom", "host4"])
        let title = element(app, "room.title")
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "room.count").label, "4/4명")
        XCTAssertFalse(element(app, "room.tournament").exists)
        var previous = title.frame
        for index in 0..<4 {
            let seat = element(app, "room.seat.\(index)")
            XCTAssertTrue(seat.exists && onScreen(app, seat), "좌석 \(index)가 안 보인다")
            XCTAssertGreaterThan(seat.frame.width, app.windows.firstMatch.frame.width - 40)
            XCTAssertGreaterThanOrEqual(seat.frame.minY, previous.maxY)
            previous = seat.frame
        }
        for id in ["room.title", "room.lock", "room.count", "room.game", "room.leave", "room.stake", "room.start"] {
            XCTAssertTrue(onScreen(app, element(app, id)), id)
        }
        XCTAssertLessThan(previous.maxY, app.buttons["room.leave"].frame.minY)
        XCTAssertTrue(app.buttons["room.seat.3.removeBot"].isHittable)
        capture(app, "room-4")
    }

    @MainActor
    func test_가장_큰_글자의_네_좌석만_스크롤되고_조건과_단추는_남는다() {
        let app = launch(["-fakeRoom", "host4"], large: true)
        let title = element(app, "room.title")
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(element(app, "room.count").label, "4/4명")
        let pinnedIDs = ["room.title", "room.lock", "room.count", "room.game", "room.leave", "room.stake", "room.start"]
        let frames = pinnedIDs.map { element(app, $0).frame }
        for id in pinnedIDs { XCTAssertTrue(onScreen(app, element(app, id)), id) }
        capture(app, "room-4-ax5")
        let firstY = element(app, "room.seat.0").frame.minY
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertLessThan(element(app, "room.seat.0").frame.minY, firstY)
        for (id, frame) in zip(pinnedIDs, frames) {
            XCTAssertEqual(element(app, id).frame.minY, frame.minY, accuracy: 1, id)
            XCTAssertTrue(onScreen(app, element(app, id)), id)
        }
        XCTAssertTrue(app.buttons["room.seat.3.removeBot"].isHittable)
        capture(app, "room-4-ax5-scrolled")
    }

    @MainActor
    func test_토너먼트_표시는_제목과_한_줄이고_빈자리에_초대와_컴퓨터가_있다() {
        let app = launch(["-fakeRoom", "tournament"])
        let badge = element(app, "room.tournament")
        XCTAssertTrue(badge.waitForExistence(timeout: 8))
        XCTAssertEqual(badge.label, "토너먼트")
        XCTAssertEqual(badge.frame.midY, element(app, "room.title").frame.midY, accuracy: 3)
        XCTAssertEqual(element(app, "room.count").frame.height, badge.frame.height, accuracy: 3, "인원 표시가 두 줄로 꺾인다")
        XCTAssertEqual(element(app, "room.count").label, "3/4명")
        XCTAssertEqual(element(app, "room.game").label, "활쏘기")
        XCTAssertTrue(app.buttons["room.seat.3.invite"].isHittable)
        XCTAssertTrue(app.buttons["room.seat.3.bot"].isHittable)
        capture(app, "room-tournament")
    }

    @MainActor
    func test_토너먼트_안내를_펼쳐_규칙을_읽고_남은_자리를_본다() {
        for large in [false, true] {
            let app = launch(["-fakeRoom", "tournament"], large: large)
            let summary = element(app, "room.tournament.guide")
            XCTAssertTrue(summary.waitForExistence(timeout: 8))
            XCTAssertTrue(summary.label.contains("대진을 무작위로 정해 준결승 둘을 동시에"))
            XCTAssertEqual(element(app, "room.tournament.remaining").label, "1자리 남았다")
            XCTAssertFalse(app.buttons["room.start"].isEnabled)
            XCTAssertTrue(onScreen(app, app.buttons["room.start"]))
            capture(app, "room-tournament-guide" + (large ? "-ax5" : ""))
            let rules = app.buttons["room.tournament.rules"]
            revealRoomItem(app, rules); rules.tap()
            XCTAssertEqual(rules.value as? String, "펼침")
            for (id, text) in [("prize", "우승자가 모두"), ("bots", "컴퓨터는 판돈을 내지 않는다"),
                               ("botWinner", "사람 가운데 가장 높이 오른 사람이"),
                               ("watch", "결승을 관전"), ("leave", "나가면 기권")] {
                let rule = element(app, "room.tournament.rule.\(id)")
                revealRoomItem(app, rule)
                XCTAssertTrue(rule.label.contains(text))
                XCTAssertTrue(onScreen(app, rule))
            }
            capture(app, "room-tournament-rules" + (large ? "-ax5" : ""))
            revealRoomItem(app, rules); rules.tap()
            XCTAssertFalse(element(app, "room.tournament.rule.prize").exists)
            let remove = app.buttons["room.seat.2.removeBot"]
            revealRoomItem(app, remove); remove.tap()
            wait(for: [expectation(for: NSPredicate(format: "label == %@", "2자리 남았다"),
                                   evaluatedWith: element(app, "room.tournament.remaining"))], timeout: 5)
            XCTAssertFalse(app.buttons["room.start"].isEnabled)
            app.terminate()
        }
    }

    @MainActor
    func test_토너먼트는_컴퓨터를_뺀_판돈을_확인하고_시작한다() {
        for (large, humans) in [(false, 2), (true, 2), (false, 4)] {
            let app = launch(["-fakeRoom", "tournament"] + (humans == 4 ? ["-fakeTournamentHumans", "4"] : []), large: large)
            XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8))
            if humans == 2 {
                let bot = app.buttons["room.seat.3.bot"]
                revealRoomItem(app, bot); bot.tap()
                let normal = app.buttons["room.bot.normal"]
                XCTAssertTrue(normal.waitForExistence(timeout: 5)); normal.tap()
            }
            let start = app.buttons["room.start"]
            XCTAssertTrue(start.waitForHittable(timeout: 8)); start.tap()
            let prize = element(app, "room.tournament.confirm.prize")
            XCTAssertTrue(prize.waitForExistence(timeout: 5))
            XCTAssertEqual(prize.label, "판돈 10만 원씩, 우승자가 \(humans * 10)만 원을 가져간다")
            XCTAssertTrue(onScreen(app, prize))
            let captureName = "room-tournament-confirm" + (humans == 4 ? "-four-humans" : large ? "-ax5" : "")
            capture(app, captureName)
            XCTAssertTrue(element(app, "room.tournament.confirm.seats").label.contains("사람 \(humans)명"))
            let cancel = app.buttons["room.tournament.confirm.cancel"]
            let confirm = app.buttons["room.tournament.confirm.start"]
            revealRoomItem(app, confirm)
            XCTAssertTrue(onScreen(app, confirm) && confirm.isEnabled)
            capture(app, captureName + "-actions")
            revealRoomItem(app, cancel); cancel.tap()
            XCTAssertTrue(prize.waitForNonExistence(timeout: 5))
            XCTAssertTrue(element(app, "room.title").exists)
            start.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 5)); revealRoomItem(app, confirm); confirm.tap()
            // 선공과 씨앗이 정해지기 전에는 들판 대신 가위바위보가 열린다.
            XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 15), "확인 뒤 대진 판의 가위바위보가 열리지 않았다")
            app.terminate()
        }
    }

    @MainActor
    func test_요트_네_명은_토너먼트_확인_없이_시작한다() {
        let app = launch(["-fakeRoom", "solo4"])
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForHittable(timeout: 8)); start.tap()
        XCTAssertTrue(app.buttons["action.roll"].waitForExistence(timeout: 15))
        XCTAssertFalse(element(app, "room.tournament.confirm.prize").exists)
    }

    private func revealRoomItem(_ app: XCUIApplication, _ item: XCUIElement) {
        let scroll = app.scrollViews.containing(.any, identifier: item.identifier).firstMatch
        for _ in 0..<12 {
            if item.exists, scroll.frame.insetBy(dx: 0, dy: 4).contains(item.frame), item.isHittable { return }
            let down = item.exists && item.frame.minY < scroll.frame.minY
            let distance = down ? scroll.frame.minY - item.frame.minY + 8 : item.frame.maxY - scroll.frame.maxY + 8
            let step = min(0.4, max(0.12, distance / scroll.frame.height))
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + (down ? step : -step))),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(item.exists && item.isHittable, item.identifier)
    }

    @MainActor
    func test_로비_상자는_다인_인원과_토너먼트를_읽는다() {
        let yacht = launch(["-fakeLobby"])
        openLobby(yacht)
        XCTAssertTrue(yacht.buttons["lobby.room.\(Self.roomIDs[2])"].label.contains("1/3명"))
        let four = yacht.buttons["lobby.room.\(Self.roomIDs[4])"]
        XCTAssertTrue(four.label.contains("3/4명"), four.label)
        XCTAssertFalse(four.label.contains("토너먼트"))
        capture(yacht, "lobby-4")
        yacht.terminate()
        let archery = launch(["-fakeLobby"])
        openLobby(archery, game: "archery")
        let tournament = archery.buttons["lobby.room.\(Self.roomIDs[4])"]
        XCTAssertTrue(tournament.label.contains("3/4명") && tournament.label.contains("토너먼트"), tournament.label)
        capture(archery, "lobby-tournament")
    }

    @MainActor
    func test_대기실은_한_줄의_조건_상자와_가로를_채운_좌석과_아래_세_단추를_보인다() {
        let app = launch(["-fakeRoom", "host"])
        let title = element(app, "room.title")
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertTrue(title.label.contains("친구끼리 한 판"), title.label)
        for id in ["room.lock", "room.count", "room.game"] {
            XCTAssertEqual(element(app, id).frame.midY, title.frame.midY, accuracy: 3, "\(id)가 제목과 한 줄이 아니다")
        }
        let seat0 = element(app, "room.seat.0")
        XCTAssertGreaterThan(seat0.frame.width, app.windows.firstMatch.frame.width - 40, "좌석이 가로를 채우지 않는다")
        XCTAssertTrue(seat0.label.contains("방장"), seat0.label)
        let leave = app.buttons["room.leave"], stake = app.buttons["room.stake"], start = app.buttons["room.start"]
        XCTAssertTrue(leave.exists && stake.exists && start.exists)
        XCTAssertEqual(leave.frame.midY, start.frame.midY, accuracy: 3)
        XCTAssertLessThan(leave.frame.maxX, stake.frame.minX + 1)
        XCTAssertLessThan(stake.frame.maxX, start.frame.minX + 1)
        XCTAssertTrue(stake.label.contains("10만 원"), stake.label)
        capture(app, "room")
    }

    @MainActor
    func test_손님은_준비를_누르고_방장은_모두_준비되면_시작이_켜진다() {
        let guest = launch(["-fakeRoom", "guest"])
        let ready = guest.buttons["room.ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 8))
        XCTAssertEqual(ready.label, "준비")
        ready.tap()
        let done = expectation(for: NSPredicate(format: "label == %@", "준비 완료"), evaluatedWith: ready)
        wait(for: [done], timeout: 5)
        XCTAssertFalse(guest.buttons["room.start"].exists)
        guest.terminate()
        let host = launch(["-fakeRoom", "host"])
        let start = host.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        wait(for: [enabled], timeout: 8)
    }

    @MainActor
    func test_방장이_판돈을_바꾸면_준비가_풀린다() {
        let app = launch(["-fakeRoom", "host"])
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)], timeout: 8)
        app.buttons["room.stake"].tap()
        let chip = app.buttons["room.stake.chip.50000"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5)); chip.tap()
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", "5만 원"), evaluatedWith: app.buttons["room.stake"])], timeout: 5)
        XCTAssertFalse(start.isEnabled)
        XCTAssertTrue(element(app, "room.seat.1").label.contains("준비 중"), element(app, "room.seat.1").label)
    }

    @MainActor
    func test_빈자리에_컴퓨터를_넣으면_늘_준비_완료로_보인다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.submit"].waitForExistence(timeout: 5)); app.buttons["create.submit"].tap()
        let bot = element(app, "room.seat.1.bot")
        XCTAssertTrue(bot.waitForExistence(timeout: 8)); bot.tap()
        let normal = app.buttons["보통"]
        XCTAssertTrue(normal.waitForExistence(timeout: 3)); normal.tap()
        let seat1 = element(app, "room.seat.1")
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS %@", "컴퓨터 (보통)"), evaluatedWith: seat1)], timeout: 5)
        XCTAssertTrue(seat1.label.contains("준비 완료"), seat1.label)
        XCTAssertTrue(app.buttons["room.start"].isEnabled)
    }

    @MainActor
    func test_가장_큰_글자에서_대기실이_화면_안에_있다() {
        let app = launch(["-fakeRoom", "host"], large: true)
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        for id in ["room.leave", "room.stake", "room.start"] { XCTAssertTrue(onScreen(app, app.buttons[id]), id) }
        capture(app, "room-ax5")
    }


    // MARK: - 시작과 돌아오기

    @MainActor
    func test_방장이_시작하면_판이_열리고_메뉴로_나가면_같은_대기실로_돌아온다() {
        let app = launch(["-fakeRoom", "host"])
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)], timeout: 8)
        start.tap()
        XCTAssertTrue(app.buttons["opening.hand.rock"].waitForExistence(timeout: 10), "판이 열리지 않았다")
        app.finishOpening()
        XCTAssertTrue(app.buttons["header.menu"].waitForHittable(timeout: 8)); app.buttons["header.menu"].tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8), "같은 대기실로 돌아오지 않았다")
        XCTAssertTrue(app.buttons["room.start"].waitForExistence(timeout: 5))
    }

    @MainActor
    func test_허브_잔액_칩은_코인으로_보인다() {
        let app = launch([])
        let chip = app.buttons["hub.balance"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        XCTAssertTrue(chip.label.hasPrefix("잔액"), chip.label)
        // 칩은 VoiceOver가 한 덩어리로 읽으므로 코인 모양은 캡처로 본다.
        capture(app, "hub-coin")
    }

    // MARK: - 초대

    private static let hitID = "00000000-0000-4000-8000-000000000042"

    @MainActor
    func test_빈자리의_초대에서_닉네임을_검색해_보내면_보냄으로_바뀐다() {
        let app = launch(["-fakeLobby"])
        openLobby(app)
        app.buttons["lobby.create"].tap()
        XCTAssertTrue(app.buttons["create.submit"].waitForExistence(timeout: 5)); app.buttons["create.submit"].tap()
        let invite = app.buttons["room.seat.1.invite"]
        XCTAssertTrue(invite.waitForExistence(timeout: 8)); invite.tap()
        let field = app.textFields["invite.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("주사")
        let hit = element(app, "invite.hit.\(Self.hitID)")
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        XCTAssertTrue(hit.label.contains("주사위#0042") && hit.label.contains("승률 62%"), hit.label)
        XCTAssertTrue(element(app, "invite.hit.00000000-0000-4000-8000-000000000911").exists, "같은 앞글자의 다른 계정이 없다")
        let send = app.buttons["invite.hit.\(Self.hitID).send"]
        XCTAssertEqual(send.label, "주사위#0042에게 초대"); send.tap()
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "주사위#0042에게 초대 보냄"), evaluatedWith: send)], timeout: 5)
        XCTAssertFalse(send.isEnabled)
        capture(app, "invite-search")
    }

    @MainActor
    func test_허브의_초대_아이콘을_누르면_팝업에서_수락해_대기실로_간다() {
        let app = launch(["-fakeInvite"])
        let icon = app.buttons["hub.invites"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
        icon.tap()
        let popup = element(app, "invite.popup")
        XCTAssertTrue(popup.waitForExistence(timeout: 5))
        for part in ["주사위#0042 님의 초대", "친구끼리 한 판", "요트 다이스", "1/2명", "판돈 10만 원"] {
            XCTAssertTrue(popup.label.contains(part), "\(part) 없음: \(popup.label)")
        }
        capture(app, "invite-popup")
        app.buttons["invite.accept"].tap()
        XCTAssertTrue(element(app, "room.title").waitForExistence(timeout: 8), "수락했는데 대기실로 가지 않았다")
        XCTAssertTrue(app.buttons["room.ready"].waitForExistence(timeout: 5))
    }

    @MainActor
    func test_초대를_거절하면_팝업이_닫히고_아이콘의_숫자가_사라진다() {
        let app = launch(["-fakeInvite"])
        let icon = app.buttons["hub.invites"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
        icon.tap()
        XCTAssertTrue(app.buttons["invite.decline"].waitForExistence(timeout: 5)); app.buttons["invite.decline"].tap()
        XCTAssertFalse(element(app, "invite.popup").waitForExistence(timeout: 2))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 없음"), evaluatedWith: icon)], timeout: 5)
    }

    @MainActor
    func test_잔액이_모자라면_수락이_막힌다() {
        let app = launch(["-fakeInvite", "big"])
        let icon = app.buttons["hub.invites"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
        icon.tap()
        let accept = app.buttons["invite.accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        XCTAssertFalse(accept.isEnabled, "판돈 50만 원인데 잔액 32만 원으로 수락할 수 있다")
        XCTAssertTrue(element(app, "invite.short").exists)
    }

    @MainActor
    func test_가장_큰_글자에서_초대_팝업이_화면_안에_있다() {
        let app = launch(["-fakeInvite"], large: true)
        let icon = app.buttons["hub.invites"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "초대 1개"), evaluatedWith: icon)], timeout: 5)
        icon.tap()
        XCTAssertTrue(app.buttons["invite.accept"].waitForExistence(timeout: 5))
        for id in ["invite.accept", "invite.decline"] { XCTAssertTrue(onScreen(app, app.buttons[id]), id) }
        capture(app, "invite-ax5")
    }

    @MainActor
    func test_사람_여럿의_4인_방에서_방장이_시작하면_여럿_가위바위보가_뜬다() {
        let app = launch(["-fakeRoom", "host4"])
        let start = app.buttons["room.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)], timeout: 8)
        start.tap()
        XCTAssertTrue(element(app, "multi.opening").waitForExistence(timeout: 10), "여럿 가위바위보가 뜨지 않았다")
        XCTAssertTrue(element(app, "multi.seat.3").exists)
        capture(app, "room-4-start-opening")
    }

    @MainActor
    func test_빈_로비의_그림과_단추로_방을_만든다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-fakeLobbyScenario", "empty"], large: large)
            openLobby(app)
            let empty = element(app, "lobby.empty")
            XCTAssertTrue(empty.waitForExistence(timeout: 5))
            XCTAssertEqual(empty.label, "열린 방이 없다")
            for id in ["lobby.empty.art", "lobby.empty", "lobby.create"] { XCTAssertTrue(onScreen(app, element(app, id)), id) }
            XCTAssertFalse(app.buttons["lobby.filters.clear"].exists)
            capture(app, large ? "lobby-empty-ax5" : "lobby-empty")
            app.buttons["lobby.create"].tap()
            XCTAssertTrue(app.buttons["create.submit"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    @MainActor
    func test_조건에_맞는_방이_없으면_필터를_풀어_다시_본다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-fakeLobbyScenario", "filtered"], large: large)
            openLobby(app)
            app.buttons["lobby.filter.noPassword"].tap()
            let clear = app.buttons["lobby.filters.clear"]
            XCTAssertTrue(clear.waitForExistence(timeout: 5))
            XCTAssertEqual(element(app, "lobby.empty").label, "조건에 맞는 방이 없다")
            if !onScreen(app, clear) { app.swipeUp() }
            XCTAssertTrue(onScreen(app, clear))
            capture(app, large ? "lobby-empty-filtered-ax5" : "lobby-empty-filtered")
            clear.tap()
            XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[1])"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["lobby.filter.openSeat"].isSelected)
            XCTAssertFalse(app.buttons["lobby.filter.noPassword"].isSelected)
            app.terminate()
        }
    }

    @MainActor
    func test_처음_읽는_로비와_대기실은_자리표시를_보인다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-fakeLobbyScenario", "loading"] + (large ? ["-roomStateReduceMotion"] : []), large: large)
            openLobby(app)
            let loading = element(app, "lobby.loading")
            XCTAssertTrue(loading.waitForExistence(timeout: 5))
            XCTAssertFalse(element(app, "lobby.empty").exists)
            capture(app, large ? "lobby-loading-ax5" : "lobby-loading")
            XCTAssertTrue(loading.waitForNonExistence(timeout: 15))
            XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[0])"].exists)
            app.terminate()

            let room = launch(["-fakeRoom", "host", "-fakeRoomLoading"] + (large ? ["-roomStateReduceMotion"] : []), large: large)
            let seats = element(room, "room.loading")
            XCTAssertTrue(seats.waitForExistence(timeout: 5))
            capture(room, large ? "room-loading-ax5" : "room-loading")
            XCTAssertTrue(seats.waitForNonExistence(timeout: 20))
            XCTAssertTrue(element(room, "room.title").exists)
            room.terminate()
        }
    }

    @MainActor
    func test_목록을_못_읽으면_다시_읽는다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby", "-fakeLobbyScenario", "error-once"], large: large)
            openLobby(app)
            let retry = app.buttons["lobby.retry"]
            XCTAssertTrue(retry.waitForExistence(timeout: 5))
            XCTAssertEqual(element(app, "lobby.error").label, "목록을 읽지 못했다")
            XCTAssertTrue(onScreen(app, retry))
            capture(app, large ? "lobby-error-ax5" : "lobby-error")
            retry.tap()
            XCTAssertTrue(app.buttons["lobby.room.\(Self.roomIDs[0])"].waitForExistence(timeout: 5))
            XCTAssertFalse(element(app, "lobby.error").exists)
            app.terminate()
        }
    }

    @MainActor
    func test_초대_검색과_받은_초대의_빈_상태를_보인다() {
        for large in [false, true] {
            let app = launch(["-fakeLobby"], large: large)
            XCTAssertTrue(app.buttons["hub.invites"].waitForHittable(timeout: 8))
            app.buttons["hub.invites"].tap()
            XCTAssertTrue(element(app, "invite.empty").waitForExistence(timeout: 5))
            for id in ["invite.empty.art", "invite.empty", "invite.close"] { XCTAssertTrue(onScreen(app, element(app, id)), id) }
            capture(app, large ? "invite-empty-ax5" : "invite-empty")
            app.buttons["invite.close"].tap()
            openLobby(app)
            app.buttons["lobby.create"].tap()
            XCTAssertTrue(app.buttons["create.submit"].waitForExistence(timeout: 5)); app.buttons["create.submit"].tap()
            let invite = app.buttons["room.seat.1.invite"]
            XCTAssertTrue(invite.waitForHittable(timeout: 8)); invite.tap()
            let field = app.textFields["invite.search"]
            XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("없는이름\n")
            let empty = element(app, "invite.search.empty")
            XCTAssertTrue(empty.waitForExistence(timeout: 5))
            if !onScreen(app, empty) { app.swipeUp() }
            XCTAssertTrue(onScreen(app, empty))
            capture(app, large ? "invite-search-empty-ax5" : "invite-search-empty")
            app.terminate()
        }
    }

}
