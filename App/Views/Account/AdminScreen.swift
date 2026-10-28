import SwiftUI

/// 관리자에게만 보이는 신고 목록. 가림 되돌리기·사진 지우기·닉네임 초기화·온라인 정지를 한다.
struct AdminScreen: View {
    let profiles: ProfileStore
    private let theme = Theme.felt
    @State private var message: String?

    private static let kindNames = ["photo": "사진", "nickname": "닉네임", "cuppong": "컵 사진", "other": "기타"]

    var body: some View {
        ZStack {
            FeltBackground()
            ScrollView {
                VStack(spacing: 12) {
                    if profiles.adminReports.isEmpty {
                        Text("처리할 신고가 없다").font(.body.weight(.medium)).foregroundStyle(theme.inkSecondary).paperCard(padding: 16)
                    }
                    ForEach(Array(profiles.adminReports.enumerated()), id: \.element.id) { index, report in
                        row(report, index: index)
                    }
                    if let message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(theme.error)
                    }
                }
                .padding(16)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("admin.reports")
            }
        }
        .environment(\.theme, theme)
        .tint(theme.brass)
        .preferredColorScheme(.dark)
        .navigationTitle("신고 관리")
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await profiles.refreshAdmin() }
        .refreshable { await profiles.refreshAdmin() }
    }

    private func row(_ report: AdminReport, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(style: 0, photo: report.photo.flatMap { Data(base64Encoded: $0) }.flatMap(UIImage.init(data:)), size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.displayName ?? "닉네임 없음").font(.headline.weight(.heavy)).foregroundStyle(theme.ink)
                    Text("\(Self.kindNames[report.kind] ?? report.kind) 신고 \(report.count)건\(report.suspended ? " · 정지됨" : "")")
                        .font(.caption.weight(.medium)).foregroundStyle(theme.inkSecondary)
                }
            }
            if let notes = report.notes, !notes.isEmpty {
                Text(notes.joined(separator: " · ")).font(.caption).foregroundStyle(theme.inkSecondary).lineLimit(3)
            }
            let actions: [(String, String)] = [("restore", "되돌리기"), ("remove_photo", "사진 지우기")]
                + (report.kind == "cuppong" ? [("remove_cuppong", "컵 사진 지우기")] : [])
                + [("reset_nickname", "닉네임 초기화"), report.suspended ? ("unsuspend", "정지 풀기") : ("suspend", "정지")]
            FlowButtons(actions: actions, index: index) { action in
                Task {
                    do { try await profiles.resolve(report, action: action); message = nil }
                    catch { message = error.localizedDescription }
                }
            }
        }
        // 첫 관리 단추가 왼쪽 아래 모서리를 차지한다.
        .paperCard(ConcentricCards.button(inset: 14))
    }
}

/// 관리 단추 줄. 큰 글자에서는 세로로 쌓는다.
private struct FlowButtons: View {
    let actions: [(String, String)]
    let index: Int
    let run: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        ScrollView(.horizontal, showsIndicators: false) {
            layout {
                ForEach(actions, id: \.0) { action, title in
                    // caption 글자의 작은 단추는 높이가 33pt라 반지름이 16.5로 줄어 카드와 동심이 깨진다.
                    // 내용 높이를 22pt(= 단추 높이 40 − 작은 단추의 위아래 여백 18) 이상으로 두어 반지름 20을 그대로 쓴다.
                    Button { run(action) } label: {
                        Text(title).font(.caption.weight(.heavy))
                            .frame(minHeight: 2 * ConcentricCards.buttonRadius - 18)
                            .brassButton(prominent: action == "restore", compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("admin.\(action).\(index)")
                }
            }
            // 단추의 아랫면 층은 4pt 아래로 그려져 스크롤 뷰 경계에 잘리므로 안쪽에 자리를 두고, 바깥 배치는 그대로 둔다.
            .padding(.bottom, 4)
        }
        .padding(.bottom, -4)
    }
}

/// 프로필이 미는 관리 화면. 값 하나뿐이라 빈 구조체다.
struct AdminRoute: Hashable {}
