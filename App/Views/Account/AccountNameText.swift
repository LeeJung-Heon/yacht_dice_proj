import SwiftUI

/// `닉네임#0042`를 닉네임과 번호로 나눠 그린다. 자리가 모자라면 닉네임만 줄이고 번호는 남긴다.
struct AccountNameText: View {
    let name: String
    var tagIdentifier: String?
    @Environment(\.theme) private var theme

    private var parts: (nickname: String, tag: String) {
        guard let hash = name.lastIndex(of: "#") else { return (name, "") }
        return (String(name[..<hash]), String(name[hash...]))
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(parts.nickname).lineLimit(1).truncationMode(.tail).layoutPriority(0)
            if !parts.tag.isEmpty {
                Text(parts.tag).lineLimit(1).fixedSize().layoutPriority(1).foregroundStyle(theme.inkSecondary)
                    .accessibilityIdentifier(tagIdentifier ?? "")
            }
        }
    }
}
