import SwiftUI
import GameCore

@MainActor @Observable
final class SnakesLoading {
    var visible = false
    var opacity = 1.0
    var failed = false
    var ready = false
    var attempt = 0
    private var shownAt: ContinuousClock.Instant?
    private var reveal: Task<Void, Never>?
    private var finish: Task<Void, Never>?
    private var generation = 0

    func begin() {
        cancel()
        ready = false; failed = false; visible = false; opacity = 1; shownAt = nil
        let run = generation
        let started = ContinuousClock.now
        reveal = Task {
            try? await Task.sleep(for: .milliseconds(200))
            let parts = started.duration(to: .now).components
            let elapsed = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
            guard !Task.isCancelled, run == generation, SceneLoadingTiming.shouldShow(elapsed: elapsed, ready: ready) else { return }
            shownAt = .now; visible = true
        }
    }

    func fail() {
        reveal?.cancel()
        failed = true; visible = true; shownAt = .now
    }

    func rendered(reduced: Bool, completion: @escaping @MainActor () -> Void) {
        guard finish == nil else { return }
        let run = generation
        finish = Task {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-snakesLoadDelay"), args.indices.contains(i + 1), let ms = Double(args[i + 1]), ms > 0 {
                try? await Task.sleep(for: .milliseconds(min(ms, 60_000)))
            }
            #endif
            guard !Task.isCancelled, run == generation else { return }
            reveal?.cancel()
            if let shownAt {
                let parts = shownAt.duration(to: .now).components
                let elapsed = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
                try? await Task.sleep(for: .seconds(SceneLoadingTiming.remainingVisible(elapsed: elapsed)))
            }
            guard !Task.isCancelled, run == generation else { return }
            let duration = reduced ? 0.12 : 0.25
            // 장면과 TimelineView가 갱신되어도 흐림을 다시 시작하지 않도록 경과 시간으로 그린다.
            let fadingAt = ContinuousClock.now
            while true {
                guard !Task.isCancelled, run == generation else { return }
                let parts = fadingAt.duration(to: .now).components
                let elapsed = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
                let progress = min(1, elapsed / duration)
                withTransaction(Transaction(animation: nil)) { opacity = 1 - progress }
                if progress == 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            // 완전히 투명해진 프레임을 전달한 뒤 화면과 접근성 준비 상태를 바꾼다.
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled, run == generation else { return }
            visible = false; ready = true; completion()
        }
    }

    func cancel() {
        generation += 1; reveal?.cancel(); finish?.cancel(); reveal = nil; finish = nil
    }
}

@MainActor
enum SnakesLoadingArt {
    private static var images: [String: UIImage] = [:]

    static func palette(_ map: Snakes.MapID) -> (base: Color, ink: Color, accent: Color) {
        let colors: (UInt32, UInt32, UInt32)
        switch map {
        case .gym: colors = (0xBFCACD, 0x203D38, 0x286B50)
        case .ice: colors = (0xC5CACD, 0x203F52, 0x366E8C)
        case .pool: colors = (0xA4C0CB, 0x153C53, 0x126080)
        case .workshop: colors = (0x1D0E06, 0xFFF0D4, 0xEBC17A)
        case .moon: colors = (0x081526, 0xE9F0FA, 0xE3C57C)
        }
        return (RGB(hex: colors.0).color, RGB(hex: colors.1).color, RGB(hex: colors.2).color)
    }

    static func image(_ name: String) -> Image {
        if let image = images[name] { return Image(uiImage: image) }
        guard let url = Bundle.main.url(forResource: name, withExtension: nil),
              let image = UIImage(contentsOfFile: url.path) else {
            preconditionFailure("검증된 로딩 그림을 읽을 수 없다: \(name)")
        }
        images[name] = image
        return Image(uiImage: image)
    }
}

// 투명도 관찰을 덮개 안에 가둬 매 프레임 RealityView까지 다시 갱신하지 않는다.
struct SnakesLoadingOverlay: View {
    let loading: SnakesLoading
    let map: Snakes.MapID
    let reduced: Bool
    let leaving: Bool
    let leave: () -> Void

    var body: some View {
        if loading.visible {
            SceneLoadingCover(identifier: "snakes.loading", title: SnakesGuide.title(map),
                background: SnakesLoadingArt.image("snakes-loading-\(map.rawValue).jpg"),
                surface: SnakesLoadingArt.palette(map).base,
                foreground: SnakesLoadingArt.palette(map).ink,
                retryForeground: map == .workshop || map == .moon ? SnakesLoadingArt.palette(map).base : .white,
                failed: loading.failed,
                retry: { loading.attempt += 1 }, leave: leave) {
                    SnakesLoadingIndicator(accent: SnakesLoadingArt.palette(map).accent, reduced: reduced)
                }
                .opacity(loading.opacity)
                .transition(.identity)
                .zIndex(1)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityHidden(leaving)
                .accessibilityLabel("\(SnakesGuide.title(map)) 판을 준비하고 있다")
                .accessibilityIdentifier("snakes.loading")
        }
    }
}

struct SnakesLoadingIndicator: View {
    let accent: Color
    let reduced: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 14) {
                ForEach(Array(["circle", "square", "triangle", "diamond"].enumerated()), id: \.offset) { index, kind in
                    let phase = (time * 1.2 - Double(index) * 0.22).truncatingRemainder(dividingBy: 1)
                    let lift = max(0, sin(phase * .pi * 2))
                    VStack(spacing: 5) {
                        SnakesLoadingArt.image("snakes-loading-token.\(kind).png").renderingMode(.template)
                            .resizable().scaledToFit().frame(width: 30, height: 38)
                            .offset(y: reduced ? 0 : -8 * lift)
                            .opacity(reduced ? 0.65 + 0.25 * sin(time * 2) : 1)
                        RoundedRectangle(cornerRadius: 3).fill(accent.opacity(0.22)).frame(width: 36, height: 7)
                    }
                }
            }.foregroundStyle(accent)
        }.accessibilityHidden(true)
    }
}
