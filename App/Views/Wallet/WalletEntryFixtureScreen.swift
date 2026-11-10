import SwiftUI

/// 지갑 내역의 세 미션 단계를 서버 없이 확인하는 고정 장면이다.
struct WalletEntryFixtureScreen: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(Array(zip(["yacht", "omok", "matgo"], ["easy", "medium", "hard"]).enumerated()), id: \.offset) { index, value in
                    WalletEntryRow(entry: WalletEntry(id: index + 1, amount: [5_000, 20_000, 50_000][index],
                                                     balanceAfter: 320_000, kind: .mission, game: value.0,
                                                     opponent: nil, level: value.1, createdAt: Date()))
                        .paperCard(padding: 14)
                }
            }.padding(16)
        }
        .background(Theme.felt.table.ignoresSafeArea())
        .environment(\.theme, Theme.felt)
    }
}
