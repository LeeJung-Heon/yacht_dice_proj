import Foundation

struct OpeningTiming: Sendable {
    var pick: Duration = .seconds(5)
    var choose: Duration = .seconds(5)
    var reveal: Duration = .milliseconds(1200)
    var tie: Duration = .milliseconds(900)
    var computerThinking: ClosedRange<Double> = 0.5...1.0
    var timeoutsEnabled = true
    static let standard = OpeningTiming()

    static func fromLaunchArguments(_ arguments: [String]) -> Self {
        var timing = Self.standard
        timing.timeoutsEnabled = !arguments.contains("-openingNoTimeout")
        if arguments.contains("-instantComputer") { timing.computerThinking = 0...0 }
        return timing
    }
}
