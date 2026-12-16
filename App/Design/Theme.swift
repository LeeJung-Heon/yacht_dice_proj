import SwiftUI

/// sRGB 성분. 테마의 원본이며 대비 계산에 쓴다.
struct RGB: Equatable, Sendable {
    let r: Double, g: Double, b: Double

    init(hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

    /// WCAG 상대 휘도.
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}

/// WCAG 대비 비율 (1...21).
func contrastRatio(_ a: RGB, _ b: RGB) -> Double {
    let (l1, l2) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
    return (l1 + 0.05) / (l2 + 0.05)
}

/// 보드게임 테이블의 펠트 팔레트를 정의한다.
struct ThemePalette: Sendable {
    let table, paper, paperLine, leather, ink, inkSecondary, brass, brassInk, success, error, ivory, pip: RGB
    let plate, scoreboard, raised, cardBottom, inkLow, scoreLow, feltLight, feltShade: RGB

    static let felt = ThemePalette(
        table: RGB(hex: 0x1D0A08), paper: RGB(hex: 0x40211C), paperLine: RGB(hex: 0x765047),
        leather: RGB(hex: 0x3A1C18), ink: RGB(hex: 0xF7F0E8), inkSecondary: RGB(hex: 0xD8C0B4),
        brass: RGB(hex: 0xD3B26D), brassInk: RGB(hex: 0x36281C), success: RGB(hex: 0x75CEA4),
        error: RGB(hex: 0xFF817A),
        ivory: RGB(hex: 0xF7F3EA), pip: RGB(hex: 0x171516),
        plate: RGB(hex: 0x351A16), scoreboard: RGB(hex: 0x2F1511), raised: RGB(hex: 0x48251D),
        cardBottom: RGB(hex: 0x25100D), inkLow: RGB(hex: 0xA89B96), scoreLow: RGB(hex: 0xB98E7E),
        feltLight: RGB(hex: 0x361511), feltShade: RGB(hex: 0x120605))

    func accented(with accent: GameAccent) -> ThemePalette {
        ThemePalette(
            table: table, paper: paper, paperLine: paperLine, leather: leather,
            ink: ink, inkSecondary: inkSecondary, brass: accent.fill, brassInk: accent.ink,
            success: success, error: error, ivory: ivory, pip: pip, plate: plate, scoreboard: scoreboard,
            raised: raised, cardBottom: cardBottom, inkLow: inkLow, scoreLow: scoreLow,
            feltLight: feltLight, feltShade: feltShade)
    }
}

/// 게임별 단추의 윗면, 글자, 아랫면 색을 정의한다.
struct GameAccent: Sendable {
    let fill, ink, deep: RGB

    static let hub = GameAccent(fill: RGB(hex: 0xD3B26D), ink: RGB(hex: 0x36281C), deep: RGB(hex: 0x9B7B41))

    static func of(_ game: GameID) -> GameAccent {
        switch game {
        case .yacht:
            GameAccent(fill: RGB(hex: 0xE8C68A), ink: RGB(hex: 0x3B2517), deep: RGB(hex: 0xAD8649))
        case .omok:
            GameAccent(fill: RGB(hex: 0x82A4ED), ink: RGB(hex: 0x152643), deep: RGB(hex: 0x4F6FAF))
        case .cuppong:
            GameAccent(fill: RGB(hex: 0x65C49A), ink: RGB(hex: 0x12392A), deep: RGB(hex: 0x3B8666))
        case .archery:
            GameAccent(fill: RGB(hex: 0xF79F79), ink: RGB(hex: 0x402016), deep: RGB(hex: 0xA9543C))
        case .alkkagi:
            GameAccent(fill: RGB(hex: 0xBD91DF), ink: RGB(hex: 0x34203F), deep: RGB(hex: 0x805FA3))
        case .matgo:
            GameAccent(fill: RGB(hex: 0xF38DA8), ink: RGB(hex: 0x46192B), deep: RGB(hex: 0xA74867))
        // 섯다는 시안 A의 연두 면을 쓰며 체크 표시·차례 고리를 함께 쓴다.
        case .seotda:
            GameAccent(fill: RGB(hex: 0xB5D97A), ink: RGB(hex: 0x24361A), deep: RGB(hex: 0x6F9740))
        // 뱀주사위는 구름 정글짐 받침의 세이지색을 쓴다.
        case .snakes:
            GameAccent(fill: RGB(hex: 0x9CB58A), ink: RGB(hex: 0x26331C), deep: RGB(hex: 0x5E7F4A))
        // 사과 게임은 시안이 제안한 사과 빨강을 쓴다.
        case .apple:
            GameAccent(fill: RGB(hex: 0xFF6856), ink: RGB(hex: 0x351410), deep: RGB(hex: 0x8B1D24))
        }
    }
}

/// 뷰가 읽는 색 토큰. `@Environment(\.theme)`.
struct Theme: Sendable {
    let palette: ThemePalette
    let isDark: Bool
    let accent: GameAccent

    var table: Color { palette.table.color }
    var paper: Color { palette.paper.color }
    var paperLine: Color { palette.paperLine.color }
    var leather: Color { palette.leather.color }
    var ink: Color { palette.ink.color }
    var inkSecondary: Color { palette.inkSecondary.color }
    var brass: Color { palette.brass.color }
    var brassInk: Color { palette.brassInk.color }
    var brassDeep: Color { accent.deep.color }
    var success: Color { palette.success.color }
    var error: Color { palette.error.color }
    var ivory: Color { palette.ivory.color }
    var plate: Color { palette.plate.color }
    var scoreboard: Color { palette.scoreboard.color }
    var raised: Color { palette.raised.color }
    var cardBottom: Color { palette.cardBottom.color }
    var inkLow: Color { palette.inkLow.color }
    var scoreLow: Color { palette.scoreLow.color }
    var feltLight: Color { palette.feltLight.color }
    var feltShade: Color { palette.feltShade.color }
    /// 주사위 눈. 상아색 면 위라 모드와 무관하게 어둡다.
    var pip: Color { palette.pip.color }

    static let felt = Theme(palette: .felt, isDark: true, accent: .hub)

    func accented(for game: GameID) -> Theme {
        let accent = GameAccent.of(game)
        return Theme(palette: palette.accented(with: accent), isDark: true, accent: accent)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.felt
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// 기본 펠트 테마를 두고 밝은 게임 화면의 상태 막대도 맞춘다.
struct ThemedRoot<Content: View>: View {
    let content: Content
    @State private var lightGameSurface = false

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .environment(\.theme, Theme.felt)
            .preferredColorScheme(lightGameSurface ? .light : .dark)
            .onPreferenceChange(LightGameSurfacePreference.self) { lightGameSurface = $0 }
            .fontDesign(.rounded)
    }
}

/// 밝은 디오라마 화면에서는 상태 막대도 어두운 글자로 읽히게 한다.
struct LightGameSurfacePreference: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool,nextValue: () -> Bool) { value = value || nextValue() }
}
