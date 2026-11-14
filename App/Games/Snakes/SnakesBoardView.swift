import SwiftUI
import RealityKit
import GameCore

struct SnakesBoardView: View {
    var loading: SnakesLoading? = nil
    var onReady: @MainActor @Sendable () -> Void = {}
    @AccessibilityFocusState private var boardFocused: Bool
    let playback: SnakesPlayback
    let top: Bool
    @State private var buildFinished: ContinuousClock.Instant?
    @State private var stage: SnakesBoardStage?
    /// 사람이 핀치로 확대하고 두 손가락으로 돌리며 끌어 옮긴 카메라. 두 번 누르거나 "원래대로"로 돌아간다.
    @State private var camera = SnakesBoardCamera()
    @State private var gestureStart: SnakesBoardCamera?
    @State private var dragStart: SnakesBoardCamera?
    @Environment(\.snakesSceneMetrics) private var metrics

    var body: some View {
        GeometryReader { geometry in
            let aspect = Float(geometry.size.height/max(1,geometry.size.width))
            if let stage {
                RealityView { content in
                    content.camera = .virtual
                    content.environment = .default
                    stage.setCamera(top: top,aspect: aspect,view: camera)
                    stage.attach(to: content)
                    stage.update(model: playback.model, motion: playback.motion, reduced: playback.reduceMotion)
                    stage.observeFrames(in: content,metrics: metrics, onReady: {
                        if let buildFinished { metrics?.noteLoading("firstFramesMs", since: buildFinished) }
                        metrics?.noteLoadingCover(loading?.visible == true)
                        onReady()
                    })
                } update: { _ in
                    stage.setCamera(top: top,aspect: aspect,view: camera)
                    stage.update(model: playback.model,motion: playback.motion,reduced: playback.reduceMotion)
                }
                .realityViewCameraControls(.none)
                .id(ObjectIdentifier(stage))
                .background {
                    #if targetEnvironment(simulator)
                    SnakesSimulatorPresentation()
                    #endif
                }
                .backgroundStyle(.clear)
                .contentShape(Rectangle())
                // 핀치로 1–3배 확대하고, 두 손가락을 돌리면 판이 손가락을 따라 돈다.
                .gesture(SimultaneousGesture(MagnifyGesture(), RotateGesture())
                    .onChanged { value in
                        let start = gestureStart ?? camera
                        if gestureStart == nil { gestureStart = camera }
                        var next = start
                        if let magnify = value.first { next.setZoom(start.zoom * Float(magnify.magnification)) }
                        if let rotate = value.second { next.yaw = start.yaw - Float(rotate.rotation.radians) }
                        camera = next
                    }
                    .onEnded { _ in gestureStart = nil })
                // 확대한 판은 끌어 옮긴다(확대 전에는 끌기를 받지 않는다).
                .simultaneousGesture(DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let start = dragStart ?? camera
                        if dragStart == nil { dragStart = camera }
                        camera.pan(from: start, screen: [Float(value.translation.width), Float(value.translation.height)],
                                   viewWidth: Float(geometry.size.width), top: top, aspect: aspect)
                    }
                    .onEnded { _ in dragStart = nil }, including: camera.zoom > 1.01 ? .all : .subviews)
                .onTapGesture(count: 2) { camera.reset() }
            } else { Color.clear }
        }
        .task(id: "\(playback.model.map.rawValue)-\(loading?.attempt ?? 0)") {
            if stage?.builder.map != playback.model.map {
                stage = nil
                loading?.begin()
                do {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-snakesLoadFail"), loading?.attempt == 0 { throw CocoaError(.fileReadUnknown) }
                    #endif
                    let readStarted = ContinuousClock.now
                    try await SnakesAssets.preload(["tokens", playback.model.map.rawValue])
                    try Task.checkCancellation()
                    guard stage?.builder.map != playback.model.map else { return }
                    metrics?.noteLoading("readMs", since: readStarted)
                    let buildStarted = ContinuousClock.now
                    stage = SnakesBoardStage(map: playback.model.map,seats: playback.model.seats)
                    metrics?.noteLoading("buildMs", since: buildStarted)
                    buildFinished = .now
                    camera.reset()
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-snakesFixture"),
                       ProcessInfo.processInfo.arguments.contains("-snakesCaptureZoom3") { camera.setZoom(3) }
                    #endif
                } catch is CancellationError {
                } catch { loading?.fail() }
            }
        }
        .accessibilityRepresentation {
            VStack {
                Text(SnakesGuide.title(playback.model.map)).accessibilityLabel("\(SnakesGuide.title(playback.model.map)), 1부터 100칸까지 판")
                    .accessibilityIdentifier("snakes.board")
                    .accessibilityValue(stage == nil || loading?.ready == false ? "불러오는 중" : "준비됨")
                    .accessibilityFocused($boardFocused)
                ForEach(1...100, id: \.self) { cell in
                    let names = playback.model.seats.filter { !$0.left && $0.cell == cell }.map(\.name)
                    Text("\(cell)칸").accessibilityLabel("\(cell)칸\(names.isEmpty ? "" : ", " + names.joined(separator: "와 "))")
                }
                let map = SnakesMap.of(playback.model.map)
                ForEach(map.ups.keys.sorted(), id: \.self) { from in
                    Text("\(SnakesGuide.upName(map.id)), \(from)칸에서 \(map.ups[from]!)칸")
                }
                ForEach(map.downs.keys.sorted(), id: \.self) { from in
                    Text("\(SnakesGuide.downName(map.id)), \(from)칸에서 \(map.downs[from]!)칸")
                }
            }
        }
        .onChange(of: loading?.ready) { _, ready in if ready == true { boardFocused = true } }
        .overlay(alignment: .topTrailing) {
            if !camera.isDefault {
                Button { camera.reset() } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(SnakesStyle.well.opacity(0.9), in: Circle())
                }
                .buttonStyle(.plain).padding(6)
                .accessibilityLabel("판 원래대로").accessibilityIdentifier("snakes.board.reset")
            }
        }
    }
}

#if targetEnvironment(simulator)
/// 여러 RealityView가 있는 시뮬레이터에서 판의 Metal 프레임이 이전 UI 트랜잭션에 묶이지 않게 한다.
private struct SnakesSimulatorPresentation: UIViewRepresentable {
    func makeUIView(context: Context) -> PresentationView { PresentationView() }
    func updateUIView(_ view: PresentationView, context: Context) { view.refresh() }

    final class PresentationView: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); refresh() }
        override func layoutSubviews() { super.layoutSubviews(); refresh() }

        func refresh() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                let area = self.convert(self.bounds, to: window)
                guard area.width > 1, area.height > 1 else { return }
                func visit(_ layer: CALayer) {
                    if let metal = layer as? CAMetalLayer {
                        let frame = layer.convert(layer.bounds, to: window.layer)
                        if abs(frame.midX-area.midX) < 2, abs(frame.midY-area.midY) < 2,
                           abs(frame.width-area.width) < 2, abs(frame.height-area.height) < 2 {
                            metal.presentsWithTransaction = false
                        }
                    }
                    layer.sublayers?.forEach(visit)
                }
                visit(window.layer)
            }
        }
    }
}
#endif
