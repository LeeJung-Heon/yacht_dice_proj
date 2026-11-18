import SwiftUI

@MainActor @Observable
final class ArcheryLoading {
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
            guard !Task.isCancelled, run == generation,
                  SceneLoadingTiming.shouldShow(elapsed: seconds(since: started), ready: ready) else { return }
            shownAt = .now; visible = true
        }
    }

    func fail() {
        cancel()
        ready = false; failed = true; visible = true; opacity = 1; shownAt = .now
    }

    func rendered(reduced: Bool, completion: @escaping @MainActor () -> Void) {
        guard finish == nil, !failed else { return }
        let run = generation
        finish = Task {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-archeryLoadDelay"), args.indices.contains(i + 1),
               let ms = Double(args[i + 1]), ms > 0 {
                try? await Task.sleep(for: .milliseconds(min(ms, 60_000)))
            }
            #endif
            guard !Task.isCancelled, run == generation else { return }
            reveal?.cancel()
            if let shownAt {
                try? await Task.sleep(for: .seconds(SceneLoadingTiming.remainingVisible(elapsed: seconds(since: shownAt))))
                let fadingAt = ContinuousClock.now
                let duration = reduced ? 0.12 : 0.25
                // 흐림은 덮개에서만 관찰하고 RealityView를 매 프레임 다시 그리지 않는다.
                while true {
                    guard !Task.isCancelled, run == generation else { return }
                    let progress = min(1, seconds(since: fadingAt) / duration)
                    withTransaction(Transaction(animation: nil)) { opacity = 1 - progress }
                    if progress == 1 { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled, run == generation else { return }
            visible = false; ready = true; completion()
        }
    }

    func cancel() {
        generation += 1; reveal?.cancel(); finish?.cancel(); reveal = nil; finish = nil
    }

    private func seconds(since instant: ContinuousClock.Instant) -> Double {
        let parts = instant.duration(to: .now).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

@MainActor enum ArcheryLoadingArt {
    static func palette(_ venue: ArcheryVenue) -> (base: Color, ink: Color, accent: Color) {
        let colors: (UInt32, UInt32, UInt32)
        switch venue {
        case .dusk: colors = (0x261C1A, 0xFFF0D8, 0xF1C18E)
        case .forest: colors = (0x415850, 0xF3F3D9, 0xD9E8A4)
        case .snow: colors = (0x8CA2B5, 0x16374A, 0x294F68)
        case .coast: colors = (0x326C7F, 0xFFF5DE, 0xF8D99D)
        }
        return (RGB(hex: colors.0).color, RGB(hex: colors.1).color, RGB(hex: colors.2).color)
    }

    static func image(_ venue: ArcheryVenue) -> Image {
        guard let image = UIImage(named: "\(venue.rawValue)-portrait.jpg") else {
            preconditionFailure("검증된 사로 그림을 읽을 수 없다: \(venue.rawValue)")
        }
        return Image(uiImage: image)
    }
}

struct ArcheryLoadingOverlay: View {
    let loading: ArcheryLoading
    let venue: ArcheryVenue
    let reduced: Bool
    let leaving: Bool
    var modal = true
    let leave: () -> Void

    var body: some View {
        if loading.visible {
            let palette = ArcheryLoadingArt.palette(venue)
            SceneLoadingCover(identifier: "archery.loading", title: venue.title,
                background: ArcheryLoadingArt.image(venue), surface: palette.base,
                foreground: palette.ink, retryForeground: venue == .snow ? .white : palette.base,
                failed: loading.failed,
                retry: { loading.attempt += 1 }, leave: leave) {
                    ArcheryLoadingIndicator(accent: palette.accent, reduced: reduced)
                }
                .opacity(loading.opacity).transition(.identity).zIndex(1)
                .accessibilityElement(children: .contain).accessibilityAddTraits(modal ? .isModal : [])
                .accessibilityHidden(leaving)
                .accessibilityLabel("\(venue.title) 사로를 준비하고 있다")
                .accessibilityIdentifier("archery.loading")
        }
    }
}

struct ArcheryLoadingIndicator: View {
    let accent: Color
    let reduced: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 20) {
                ForEach(0..<3) { index in
                    let pulse = (sin(time * 3 - Double(index) * 0.7) + 1) / 2
                    Image(systemName: "target").font(.system(size: 32, weight: .medium))
                        .scaleEffect(reduced ? 1 : 0.9 + 0.12 * pulse)
                        .opacity(0.45 + 0.55 * pulse)
                }
            }.foregroundStyle(accent).frame(height: 44)
        }.accessibilityHidden(true)
    }
}
