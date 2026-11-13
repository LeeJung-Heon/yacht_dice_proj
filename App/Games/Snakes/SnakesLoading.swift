import SwiftUI
import GameCore

@MainActor @Observable
final class SnakesLoading {
    var visible = false
    var failed = false
    var ready = false
    var attempt = 0
    private var shownAt: ContinuousClock.Instant?
    private var reveal: Task<Void, Never>?
    private var finish: Task<Void, Never>?
    private var generation = 0

    func begin() {
        cancel()
        ready = false; failed = false; visible = false; shownAt = nil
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
            withAnimation(.easeOut(duration: duration)) { visible = false }
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, run == generation else { return }
            ready = true; completion()
        }
    }

    func cancel() {
        generation += 1; reveal?.cancel(); finish?.cancel(); reveal = nil; finish = nil
    }
}

@MainActor
enum SnakesLoadingArt {
    private static var images: [String: UIImage] = [:]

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
