import Foundation

extension SoundSynth {
    /// 승인된 sounds.js의 44.1kHz Float32 합성식을 유지하고 온라인 나가기 소리를 더한다.
    static func snakes(_ sound: SnakesSound) -> [Float] {
        let duration = Double(sound.milliseconds)/1000
        var pcm = SnakesPCM(duration: duration)
        switch sound {
        case .rollA:
            for (i,at) in [0.0,0.045,0.13,0.19,0.29,0.36,0.48,0.56,0.69,0.76].enumerated() { pcm.tock(at,scale: i.isMultiple(of: 2) ? 0.96 : 1.07) }
        case .land: pcm.tock(0)
        case .stack:
            pcm.tone(0,0.16,660,660,0.6,6); pcm.tone(0.05,0.13,880,880,0.4,6)
        case .win:
            for (i,f) in [523.25,659.25,783.99,1046.5].enumerated() { pcm.tone(Double(i)*0.09,0.38,f,f,0.65,4) }
        case .lose:
            for (i,f) in [329.63,261.63].enumerated() { pcm.tone(Double(i)*0.12,0.22,f,f,0.8,5) }
        case .double:
            pcm.tone(0,0.13,784,784); pcm.tone(0.13,0.13,784,784); pcm.tone(0.23,0.14,1047,1047,0.8)
        case .bounce:
            pcm.tone(0,0.16,600,330); pcm.tone(0.12,0.15,450,260,0.65)
        case .iceSlide:
            pcm.noise(0,0.75,3400,1.8,0.6,3,true); pcm.tone(0,0.75,880,440,0.25,2)
        case .wave:
            pcm.noise(0,1.2,650,1.4,2,1,true); pcm.noise(0.16,1.04,2300,1.6,0.38,1,true); pcm.tone(0.15,1.05,160,95,0.20,2)
        case .conveyor:
            for (i,at) in [0.0,0.14,0.28,0.42].enumerated() {
                let f: Double = i.isMultiple(of: 2) ? 240 : 480
                pcm.tone(at,0.14,f,f); pcm.noise(at,0.09,1000,4,0.5)
            }
        case .gravity: pcm.tone(0,0.65,280,110,0.8,1.5)
        case .leave:
            // 말이 작아져 사라지는 320ms 동안 부드러운 하강음과 짧은 바람을 잇는다.
            pcm.tone(0,0.32,620,190,0.55,2.7)
            pcm.noise(0,0.24,1400,0.8,0.2,5)
        default:
            guard let (a,b) = sound.frequencies else { return [] }
            let map = sound.rawValue.split(separator: "-")[0]
            if sound.rawValue.hasSuffix("step") {
                pcm.noise(0,duration,b,map == "ice" ? 1.4 : 6,1)
                pcm.tone(0,duration,a,a*0.6,map == "pool" ? 0.5 : 0.25,6)
            } else if sound.rawValue.hasSuffix("up") {
                for i in 0..<6 {
                    let at = Double(i)*(duration-0.16)/5, f = a+(b-a)*Double(i)/5
                    pcm.tone(at,0.16,f,f,0.6,5)
                    pcm.noise(at,0.1,map == "gym" ? 2800 : map == "workshop" ? 900 : 1500,6,0.3)
                }
            } else {
                pcm.noise(0,duration,map == "ice" ? 3800 : map == "pool" ? 1500 : 800,2,map == "pool" ? 1.4 : 0.5,3,true)
                pcm.tone(0,duration,a,b,map == "moon" ? 0.75 : 0.3,2)
                if map == "pool" { pcm.noise(duration-0.2,0.2,2600,3,0.8) }
            }
        }
        return normalized(pcm.samples,peak: sound.peak)
    }
}

private struct SnakesPCM {
    var samples: [Float]
    var seed: UInt32 = 173
    private let rate = 44_100.0
    init(duration: Double) { samples = Array(repeating: 0,count: Int(ceil(duration*44_100))) }

    mutating func tone(_ at: Double,_ duration: Double,_ f0: Double,_ f1: Double,_ amplitude: Double = 1,_ decay: Double = 6) {
        var phase = 0.0
        let start = Int((at*rate).rounded())
        for i in 0..<Int(ceil(duration*rate)) {
            let index = start+i
            if index >= samples.count { break }
            let time = Double(i)/rate, u = time/duration
            phase += 2 * .pi * (f0+(f1-f0)*u)/rate
            let attack = min(1,time/0.004), tail = min(1,(1-u)/0.07)
            samples[index] = Float(Double(samples[index]) + sin(phase)*amplitude*exp(-u*decay)*attack*tail)
        }
    }

    mutating func noise(_ at: Double,_ duration: Double,_ frequency: Double,_ q: Double,_ amplitude: Double = 1,_ decay: Double = 8,_ swell: Bool = false) {
        let w = 2 * .pi * frequency/rate, r = exp(-w/(2*q)), start = Int((at*rate).rounded())
        var y1 = 0.0, y2 = 0.0
        for i in 0..<Int(ceil(duration*rate)) {
            let index = start+i
            if index >= samples.count { break }
            let u = Double(i)/(duration*rate)
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let random = Double(seed)/4_294_967_296*2-1
            let x = random*(swell ? 1 : exp(-u*decay))
            let y = (1-r)*x+2*r*cos(w)*y1-r*r*y2
            y2 = y1; y1 = y
            samples[index] = Float(Double(samples[index]) + y*amplitude*(swell ? pow(sin(.pi*u),2) : 1)*min(1,(1-u)/0.06))
        }
    }

    mutating func tock(_ at: Double,scale: Double = 1) {
        noise(at,0.08,700*scale,8,0.9); noise(at,0.08,1300*scale,10,0.4)
        noise(at,0.08,3600*scale,12,0.42); noise(at,0.08,130*scale,3,1.125)
    }
}
