import GameCore

enum SnakesSound: String, CaseIterable, Sendable {
    case rollA, land, stack, win, lose, double, bounce, iceSlide, wave, conveyor, gravity, leave
    case gymStep = "gym-step", gymUp = "gym-up", gymDown = "gym-down"
    case iceStep = "ice-step", iceUp = "ice-up", iceDown = "ice-down"
    case poolStep = "pool-step", poolUp = "pool-up", poolDown = "pool-down"
    case workshopStep = "workshop-step", workshopUp = "workshop-up", workshopDown = "workshop-down"
    case moonStep = "moon-step", moonUp = "moon-up", moonDown = "moon-down"

    var milliseconds: Int {
        switch self {
        case .rollA: 860; case .land: 110; case .stack: 180; case .win: 650; case .lose: 340
        case .double: 370; case .bounce: 270; case .iceSlide: 750; case .wave: 1200; case .conveyor: 560; case .gravity: 650
        case .leave: 320
        case .gymStep: 95; case .gymUp: 1080; case .gymDown: 1250
        case .iceStep: 105; case .iceUp: 1120; case .iceDown: 1320
        case .poolStep: 130; case .poolUp: 1050; case .poolDown: 1380
        case .workshopStep: 100; case .workshopUp: 1250; case .workshopDown: 1100
        case .moonStep: 110; case .moonUp: 1400; case .moonDown: 1500
        }
    }
    var peak: Float {
        switch self {
        case .rollA: 0.535; case .land: 0.44; case .stack: 0.36; case .win: 0.52; case .lose: 0.39
        case .double, .wave: 0.48; case .bounce, .iceSlide: 0.43; case .conveyor: 0.40; case .gravity: 0.42
        case .leave: 0.34
        default: rawValue.hasSuffix("step") ? 0.32 : 0.46
        }
    }
    var frequencies: (Double,Double)? {
        switch self {
        case .gymStep: (950,2500); case .gymUp: (640,1180); case .gymDown: (900,240)
        case .iceStep: (3200,4700); case .iceUp: (880,1568); case .iceDown: (1800,420)
        case .poolStep: (320,2400); case .poolUp: (440,1047); case .poolDown: (950,180)
        case .workshopStep: (220,720); case .workshopUp: (260,780); case .workshopDown: (700,180)
        case .moonStep: (160,450); case .moonUp: (220,1320); case .moonDown: (660,110)
        default: nil
        }
    }
}

@MainActor
enum SnakesSounds {
    static func sounds(for event: Snakes.Event, map: Snakes.MapID, mySeat: Int) -> [SnakesSound] {
        func themed(_ suffix: String) -> SnakesSound { SnakesSound(rawValue: "\(map.rawValue)-\(suffix)")! }
        switch event {
        case .rolled: return [.rollA,.land]
        case .walked(_,let path): return Array(repeating: themed("step"),count: path.count)
        case .climbed: return [themed("up")]
        case .descended: return [themed("down")]
        case .iceSlid: return [.iceSlide]
        case .conveyed: return [.conveyor]
        case .cratered: return [.gravity]
        case .wave: return [.wave]
        case .stacked: return [.stack]
        case .double: return [.double]
        case .bounced: return [.bounce]
        case .won(let seat), .lastStanding(let seat): return [seat == mySeat ? .win : .lose]
        case .left: return [.leave]
        case .roundEnded, .turn: return []
        }
    }

    static func play(_ sound: SnakesSound, output: (SnakesSound) -> Void = {
        SoundPlayer.shared.play(SoundSynth.snakes($0),key: "snakes.\($0.rawValue)")
    }) {
        guard FeedbackSettings.soundEnabled else { return }
        output(sound)
    }
}
