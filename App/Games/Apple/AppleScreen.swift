import SwiftUI
import GameCore

/// 사과 게임의 꾸미지 않은 최소 화면. 내 판의 숫자 격자를 끌어 사각형을 선택하고, 놓을 때 합이 10이면 지운다.
/// 위에는 남은 시간과 내 점수, 컴퓨터가 있으면 그 점수를 보이고, 끝나면 순위와 다시 하기·나가기를 띄운다.
struct AppleScreen: View {
    let match: AppleLocalMatch
    let onAgain: () -> Void
    let onReturn: () -> Void
    @State private var drag: AppleDrag?
    private let theme = Theme.felt.accented(for: .apple)

    private var board: AppleGame.State { match.boards[0] }
    private var selected: AppleGame.Rect? { drag?.rect }

    var body: some View {
        VStack(spacing: 12) {
            header
            if match.levels.count > 1 { opponents }
            grid
            sum
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(theme.ink)
        .background(theme.table.ignoresSafeArea())
        .overlay {
            if case .finished(let ending) = match.phase { result(ending) }
        }
        .environment(\.theme, theme)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            Button(action: onReturn) { Image(systemName: "chevron.left").font(.title3.weight(.bold)) }
                .accessibilityLabel("나가기").accessibilityIdentifier("apple.exit")
            Spacer()
            // 남은 시간은 끝나는 시각에서 계산하므로 화면은 주기적으로 다시 읽기만 한다.
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text("\(Int(match.remaining.rounded(.up)))초")
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .accessibilityIdentifier("apple.timer")
            }
            Spacer()
            Text("\(match.scores[0])점")
                .font(.title3.weight(.heavy)).monospacedDigit()
                .accessibilityLabel("내 점수 \(match.scores[0])")
                .accessibilityIdentifier("apple.score.0")
        }
    }

    private var opponents: some View {
        HStack(spacing: 8) {
            ForEach(1..<match.levels.count, id: \.self) { seat in
                VStack(spacing: 2) {
                    Text(match.names[seat]).font(.caption.weight(.bold)).foregroundStyle(theme.inkSecondary)
                    Text("\(match.scores[seat])").font(.headline.weight(.heavy)).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(theme.paper, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(match.names[seat]) \(match.scores[seat])점")
                .accessibilityIdentifier("apple.score.\(seat)")
            }
        }
    }

    private var grid: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                ForEach(0..<board.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<board.columns, id: \.self) { column in cell(column: column, row: row) }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(size: proxy.size))
        }
        .aspectRatio(CGFloat(max(board.columns, 1)) / CGFloat(max(board.rows, 1)), contentMode: .fit)
    }

    private func cell(column: Int, row: Int) -> some View {
        let value = board.cells[row * board.columns + column]
        let picked = selected.map { (($0.minColumn)...($0.maxColumn)).contains(column) && (($0.minRow)...($0.maxRow)).contains(row) } ?? false
        return ZStack {
            if picked { theme.raised }
            if value > 0 {
                Circle().fill(theme.brass).padding(2)
                Text("\(value)").font(.headline.weight(.heavy)).foregroundStyle(theme.brassInk)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value > 0 ? "\(value)" : "빈 칸")
        .accessibilityIdentifier("apple.cell.\(column).\(row)")
    }

    private var sum: some View {
        let total = selected.map { AppleGame.sum(in: $0, of: board) } ?? 0
        return Text("합 \(total)")
            .font(.title3.weight(.heavy)).monospacedDigit()
            .foregroundStyle(total == AppleGame.target ? theme.success : theme.ink)
            .accessibilityIdentifier("apple.sum")
    }

    /// 처음 닿은 칸에서 시작해 끄는 동안 사각형을 넓히고, 놓으면 판 세션에 넘긴다. 합이 10이 아니면 판 세션이 받지 않는다.
    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard match.phase == .playing else { drag = nil; return }
                if drag == nil {
                    drag = AppleDrag(size: size, columns: board.columns, rows: board.rows, start: value.startLocation)
                }
                drag?.move(to: value.location)
            }
            .onEnded { _ in
                if let rect = selected { match.play(rect) }
                drag = nil
            }
    }

    private func result(_ ending: AppleLocalMatch.Ending) -> some View {
        let ranked = match.levels.count > 1
        return VStack(spacing: 12) {
            Text(ending == .timeUp ? "시간이 다 됐다" : "더 지울 수 없다")
                .font(.title2.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("apple.result.title")
            ForEach(match.standings, id: \.seat) { standing in
                HStack {
                    if ranked { Text("\(standing.rank ?? 1)등").frame(width: 44, alignment: .leading) }
                    Text(standing.name)
                    Spacer()
                    Text("\(standing.total)점").monospacedDigit()
                }
                .font(.headline.weight(standing.isMe ? .heavy : .regular))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("apple.result.row.\(standing.seat)")
            }
            HStack(spacing: 8) {
                Button(action: onAgain) { Text("다시 하기").frame(maxWidth: .infinity).brassButton(prominent: true, compact: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("apple.again")
                Button(action: onReturn) { Text("나가기").frame(maxWidth: .infinity).brassButton(prominent: false, compact: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("apple.leave")
            }
        }
        .padding(20)
        .frame(maxWidth: 420)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: 24))
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.5).ignoresSafeArea())
    }
}
