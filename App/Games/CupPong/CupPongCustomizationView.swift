import SwiftUI
import PhotosUI
import GameCore

struct CupPongCustomizationView: View {
    let service: SupabaseService
    var store: CupPongCustomizationStore = .shared
    @Environment(\.theme) private var inheritedTheme
    private var theme: Theme { inheritedTheme.accented(for: .cuppong) }
    @Environment(\.dismiss) private var dismiss
    @State private var selectedCup = 9
    @State private var selection: PhotosPickerItem?
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var syncMessage: String?
    @State private var needsSync = false
    private let rows = [[0, 1, 2, 3], [4, 5, 6], [7, 8], [9]]

    var body: some View {
        let photoButtonTitle = store.image(for: selectedCup) == nil ? "사진 넣기" : "사진 바꾸기"
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 5) {
                        Text("나만의 컵").font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        Text("사진 한 장으로, 우리만의 게임").font(.subheadline).foregroundStyle(theme.inkSecondary)
                    }.padding(.top, 10)
                    CupPongTableView(cups: (0..<10).map { $0 == selectedCup }, owner: "컵 \(selectedCup + 1)",
                                     ball: nil, vanishing: nil, customization: store, focusedCup: selectedCup)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: ConcentricCards.cupPreview.outerRadius))
                        .overlay(alignment: .bottomLeading) {
                            Text("CUP \(String(format: "%02d", selectedCup + 1))").font(.caption.monospaced().weight(.bold))
                                .padding(12)
                                .background(theme.paper, in: RoundedRectangle(cornerRadius: ConcentricCards.cupPreview.innerRadius))
                                .padding(ConcentricCards.cupPreview.inset)
                        }
                    VStack(spacing: 8) {
                        ForEach(rows.indices, id: \.self) { row in
                            HStack(spacing: 12) {
                                ForEach(rows[row], id: \.self) { cup in cupButton(cup) }
                            }
                        }
                    }
                    .disabled(isBusy)
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $selection, matching: .images, photoLibrary: .shared()) {
                            CupPongPhotoPickerLabel(title: photoButtonTitle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cuppong.customize.photo")
                        .disabled(isBusy)
                        Button {
                            isBusy = true
                            Task {
                                defer { isBusy = false }
                                do {
                                    try store.removeImage(for: selectedCup)
                                    needsSync = true
                                    await sync()
                                } catch { errorMessage = error.localizedDescription }
                            }
                        } label: {
                            Image(systemName: "trash.fill").frame(width: 48, height: 48)
                                .paperCard(padding: 0, cornerRadius: 20, fill: theme.raised)
                        }
                        .accessibilityLabel("선택한 컵 사진 삭제")
                        .accessibilityIdentifier("cuppong.customize.remove")
                        .disabled(isBusy || store.image(for: selectedCup) == nil)
                    }
                    VStack(spacing: 6) {
                        if isBusy { ProgressView("사진을 적용하는 중…").tint(theme.brass) }
                        Text("온라인 대전에서는 상대에게도 보입니다.").font(.caption)
                        Text("사진은 가운데를 정사각형으로 잘라 컵에 붙입니다.")
                            .font(.caption2).foregroundStyle(theme.inkSecondary)
                        if let syncMessage {
                            Text(syncMessage).font(.caption).multilineTextAlignment(.center)
                        }
                        if needsSync, !isBusy {
                            Button("온라인 공유 다시 시도") {
                                isBusy = true
                                Task { await sync(); isBusy = false }
                            }.font(.caption.weight(.semibold))
                        }
                    }
                }.padding(.horizontal, 22).padding(.bottom, 24)
            }
            .background { FeltBackground() }.foregroundStyle(theme.ink)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }.foregroundStyle(theme.brass).disabled(isBusy)
                        .accessibilityIdentifier("cuppong.customize.done")
                }
            }
            .toolbarBackground(theme.table, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .interactiveDismissDisabled(isBusy)
            .task(id: selection) {
                guard let selection else { return }
                let cup = selectedCup
                isBusy = true
                defer { isBusy = false; self.selection = nil }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else {
                        throw CupPongCustomizationStore.PhotoError.invalidImage
                    }
                    try Task.checkCancellation()
                    try store.setImage(data: data, for: cup)
                    needsSync = true
                    await sync()
                } catch is CancellationError { }
                catch { errorMessage = error.localizedDescription }
            }
            .alert("사진을 적용하지 못했습니다", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("확인", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
        .tint(theme.brass)
        .environment(\.theme, theme)
    }

    private func cupButton(_ cup: Int) -> some View {
        Button { selectedCup = cup } label: {
            ZStack {
                Circle().fill(selectedCup == cup ? theme.brass : theme.paper)
                if let image = store.image(for: cup) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(Circle())
                } else {
                    Text("\(cup + 1)").font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(selectedCup == cup ? theme.brassInk : theme.ink)
                }
            }
            .frame(width: 48, height: 48)
            .overlay(Circle().strokeBorder(selectedCup == cup ? theme.brass : theme.paperLine, lineWidth: 3).padding(-3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("컵 \(cup + 1)\(store.image(for: cup) != nil ? ", 사진 있음" : "")")
        .accessibilityAddTraits(selectedCup == cup ? .isSelected : [])
        .accessibilityIdentifier("cuppong.customize.cup.\(cup)")
    }

    private func sync() async {
        do {
            try await CupPongPhotoService(service: service).publish(store)
            needsSync = false
            syncMessage = "온라인 공유 완료"
        } catch {
            syncMessage = "기기에 저장했습니다. 온라인 공유는 다시 시도해 주세요."
        }
    }
}

/// 단추의 여백까지 사진 선택기의 label 안에 두어 보이는 면 전체가 눌리게 한다.
private struct CupPongPhotoPickerLabel: View {
    let title: String

    nonisolated init(title: String) { self.title = title }

    var body: some View {
        Label(title, systemImage: "photo.fill")
            .frame(maxWidth: .infinity)
            .brassButton(prominent: true)
            .contentShape(RoundedRectangle(cornerRadius: 20))
    }
}
