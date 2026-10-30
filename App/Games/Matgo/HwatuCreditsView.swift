import SwiftUI

enum HwatuCredits {
    static let originalURL = URL(string: "https://commons.wikimedia.org/wiki/File:Hwatu_overview.svg")!
    static let licenseURL = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/deed.ko")!
    /// 다듬은 앞면·새 뒷면의 SVG·PNG와 출처 문서를 DRM 없이 받는 공개 묶음이다.
    static let modifiedArtworkURL: URL? = URL(string: "https://github.com/LeeJung-Heon/yacht-dice-hwatu")
}

/// 설정과 앞으로 만들 맞고 메뉴에서 함께 여는 그림 출처다.
struct HwatuCreditsView: View {
    private let theme = Theme.felt

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    HwatuCardView(card: .m01Gwang).frame(width: 46)
                    HwatuCardView(card: .m08Gwang).frame(width: 46)
                    HwatuCardView().frame(width: 46)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Marcus Richert")
                        .font(.title3.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("hwatu.credits.author")
                    Text("Louie Mantia, Jr.의 도안을 바탕으로 했다.")
                    Link("위키미디어 공용 원본", destination: HwatuCredits.originalURL)
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityIdentifier("hwatu.credits.original")
                }
                .creditSurface(theme: theme)

                VStack(alignment: .leading, spacing: 12) {
                    Link("CC BY-SA 4.0", destination: HwatuCredits.licenseURL)
                        .font(.headline)
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityIdentifier("hwatu.credits.license")
                    Text("다듬은 그림도 같은 라이선스로 공개한다.")
                        .accessibilityIdentifier("hwatu.credits.shareAlike")
                    Text("Yacht Dice project · 2026.10.29")
                        .font(.subheadline.weight(.semibold))
                    Text("앞면을 나눠 비율·테두리·모서리·바탕·쌍피 표식을 다듬고, 뒷면을 새로 그렸다.")
                    Text("원본은 Spenĉjo의 2024년 SVG 최적화판이다.")
                        .font(.subheadline)
                        .foregroundStyle(theme.inkSecondary)
                    if let url = HwatuCredits.modifiedArtworkURL {
                        Link("다듬은 그림", destination: url)
                            .frame(minHeight: 44, alignment: .leading)
                            .accessibilityIdentifier("hwatu.credits.modifiedSource")
                    }
                    Text("뒷면: Yacht Dice project · CC BY-SA 4.0.")
                        .accessibilityIdentifier("hwatu.credits.back")
                }
                .creditSurface(theme: theme)
            }
            .padding(16)
        }
        .background { FeltBackground() }
        .foregroundStyle(theme.ink)
        .tint(theme.brass)
        .navigationTitle("화투 그림 출처")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func creditSurface(theme: Theme) -> some View {
        self
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(theme.paper, in: RoundedRectangle(cornerRadius: 24))
    }
}
