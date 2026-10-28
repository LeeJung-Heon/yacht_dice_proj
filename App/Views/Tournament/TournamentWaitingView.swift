import SwiftUI

/// 내 준결승은 끝났지만 다른 준결승의 결과를 기다리는 화면이다.
struct TournamentWaitingView: View {
    let presentation: TournamentPresentation
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("준결승을 이겼다")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(theme.ivory)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tournament.waiting")
            TournamentBracketView(presentation: presentation)
            Text("다른 준결승이 끝나면 결승이 열린다")
                .font(.callout.weight(.semibold))
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
