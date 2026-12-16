import Testing
@testable import YachtDice

@Suite("테마 대비")
struct ThemeTests {
    @Test("사과 게임의 점수, 시간, 합과 결과 버튼이 바탕과 구분된다")
    func 사과_대비() {
        for surface in [AppleStyle.panel, AppleStyle.secondary, AppleStyle.primary] {
            #expect(contrastRatio(AppleStyle.ink, surface) >= 4.5)
        }
        for sum in [6, 10, 15] {
            let selection = AppleStyle.Selection(sum: sum)
            #expect(contrastRatio(AppleStyle.ink, selection.tone) >= 4.5)
            #expect(contrastRatio(selection.tone, selection.wash) >= 3)
        }
        #expect(contrastRatio(AppleStyle.panel, AppleStyle.number) >= 4.5)
        #expect(contrastRatio(AppleStyle.secondary, AppleStyle.number) >= 4.5)
        #expect(contrastRatio(AppleStyle.panel, AppleStyle.yellow) >= 4.5)
        #expect(contrastRatio(AppleStyle.crownInk, AppleStyle.gold) >= 4.5)
        #expect(contrastRatio(AppleStyle.ink, AppleStyle.score) >= 3)
        #expect(contrastRatio(AppleStyle.ink, AppleStyle.warning) >= 3)
        #expect(contrastRatio(AppleStyle.yellow, AppleStyle.warning) >= 3)
        #expect(contrastRatio(AppleStyle.progress, AppleStyle.track) >= 3)
        #expect(contrastRatio(AppleStyle.yellow, AppleStyle.urgentTrack) >= 3)
    }

    @Test("활쏘기는 승인된 살구색 강조색을 쓴다")
    func 활쏘기_색() {
        #expect(GameAccent.of(.archery).fill == RGB(hex: 0xF79F79))
        #expect(GameAccent.of(.archery).ink == RGB(hex: 0x402016))
        #expect(GameAccent.of(.archery).deep == RGB(hex: 0xA9543C))
    }

    @Test("펠트 팔레트의 글자 조합이 모두 4.5:1 이상이다")
    func 펠트_대비() {
        let palette = ThemePalette.felt
        let pairs: [(String, RGB, RGB)] = [
            ("ink/table", palette.ink, palette.table),
            ("ink/feltLight", palette.ink, palette.feltLight),
            ("ink/paper", palette.ink, palette.paper),
            ("inkSecondary/paper", palette.inkSecondary, palette.paper),
            ("inkSecondary/plate", palette.inkSecondary, palette.plate),
            ("inkSecondary/raised (최근 결과·온라인 상태 배지)", palette.inkSecondary, palette.raised),
            ("ink/scoreboard", palette.ink, palette.scoreboard),
            ("inkLow/scoreboard (고정 캡션)", palette.inkLow, palette.scoreboard),
            ("success/scoreboard", palette.success, palette.scoreboard),
            ("scoreLow/scoreboard", palette.scoreLow, palette.scoreboard),
            ("inkLow/feltLight", palette.inkLow, palette.feltLight),
            ("ink/raised", palette.ink, palette.raised),
            ("ink/leather (꺼진 명패)", palette.ink, palette.leather),
            ("hub gold/table", GameAccent.hub.fill, palette.table),
            ("brassInk/brass", palette.brassInk, palette.brass),
            ("pip/ivory", palette.pip, palette.ivory),
        ]
        for (name, a, b) in pairs {
            #expect(contrastRatio(a, b) >= 4.5, "\(name) 대비 \(contrastRatio(a, b))")
        }
    }

    @Test("게임 강조색의 글자가 읽히고 바탕과 구분된다", arguments: GameID.allCases)
    func 강조_대비(game: GameID) {
        let accent = GameAccent.of(game)
        let palette = ThemePalette.felt
        #expect(contrastRatio(accent.ink, accent.fill) >= 4.5)
        let surfaces: [(String, RGB)] = [
            ("table", palette.table),
            ("paper", palette.paper),
            ("raised", palette.raised),
            ("plate", palette.plate),
        ]
        for (name, surface) in surfaces {
            let ratio = contrastRatio(accent.fill, surface)
            #expect(ratio >= 4.5, "\(game) 강조색/\(name) 대비 \(ratio)")
        }
    }

    @Test("온라인 오류 글자는 paper 위에서 4.5:1 이상이다")
    func 온라인_오류_대비() {
        let palette = ThemePalette.felt
        let ratio = contrastRatio(palette.error, palette.paper)
        #expect(ratio >= 4.5, "온라인 오류/paper 대비 \(ratio)")
    }

    @Test("강조 테마는 brass 계열만 바꾼다", arguments: GameID.allCases)
    func 강조_테마(game: GameID) {
        let base = Theme.felt
        let accented = base.accented(for: game)
        let accent = GameAccent.of(game)
        #expect(accented.palette.brass == accent.fill)
        #expect(accented.palette.brassInk == accent.ink)
        #expect(accented.palette.table == base.palette.table)
        #expect(accented.palette.paper == base.palette.paper)
        #expect(accented.palette.paperLine == base.palette.paperLine)
        #expect(accented.palette.leather == base.palette.leather)
        #expect(accented.palette.ink == base.palette.ink)
        #expect(accented.palette.inkSecondary == base.palette.inkSecondary)
        #expect(accented.palette.success == base.palette.success)
        #expect(accented.palette.error == base.palette.error)
        #expect(accented.palette.ivory == base.palette.ivory)
        #expect(accented.palette.pip == base.palette.pip)
        #expect(accented.palette.plate == base.palette.plate)
        #expect(accented.palette.scoreboard == base.palette.scoreboard)
        #expect(accented.palette.raised == base.palette.raised)
        #expect(accented.palette.cardBottom == base.palette.cardBottom)
        #expect(accented.palette.inkLow == base.palette.inkLow)
        #expect(accented.palette.scoreLow == base.palette.scoreLow)
        #expect(accented.palette.feltLight == base.palette.feltLight)
        #expect(accented.palette.feltShade == base.palette.feltShade)
    }

    @Test("강조 테마는 게임 단추의 아랫면 색을 제공한다", arguments: GameID.allCases)
    func 강조_아랫면(game: GameID) {
        #expect(Theme.felt.accent.deep == GameAccent.hub.deep)
        #expect(Theme.felt.accented(for: game).accent.deep == GameAccent.of(game).deep)
    }

    @Test("대비 계산: 흑백은 21, 같은 색은 1")
    func 대비_공식() {
        #expect(abs(contrastRatio(RGB(hex: 0x000000), RGB(hex: 0xFFFFFF)) - 21) < 0.01)
        #expect(abs(contrastRatio(RGB(hex: 0x808080), RGB(hex: 0x808080)) - 1) < 0.001)
    }
}
