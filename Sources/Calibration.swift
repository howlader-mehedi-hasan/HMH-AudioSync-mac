import Accelerate
import CoreAudio
import Foundation

struct Reading {
    let ms: Double
    let spread: Double
}

enum Calibration {
    static let weak = AudioFailure("Couldn’t isolate three consistent tones. Move the mic closer, turn off noise reduction and try again.")
    static func measure(_ samples: [Float], rate: Double, start: Double) throws -> Reading {
        guard (8000...192000).contains(rate), start.isFinite, abs(start)<2 else { throw weak }
        let n = Int(rate * 0.04)
        var pulse = [Float](repeating: 0, count: n)
        ASChirp(&pulse, UInt32(n), rate)
        let power = vDSP.sumOfSquares(pulse)
        var results = [Double]()
        for i in 0..<3 {
            let at = start + Double(i)*1.70
            let lo = max(0, Int((at-0.02)*rate))
            let hi = min(samples.count, Int((at+1.50)*rate))
            guard hi-lo > n else { throw weak }
            let section = samples[lo..<hi]
            let corr = vDSP.correlate(section, withKernel: pulse)
            let peaks = vDSP.absolute(corr)
            let maxPeak = vDSP.indexOfMaximum(peaks)
            let ix = lo+Int(maxPeak.0)
            let magnitude = maxPeak.1
            let strength = vDSP.sumOfSquares(samples[ix..<(ix+n)])
            guard magnitude.isFinite, strength > Float(n)*1e-10,
                  magnitude > 0.24*sqrt(power*strength),
                  magnitude > 6*vDSP.rootMeanSquare(peaks) else { throw weak }
            // The first strong arrival is more useful than a later wall reflection.
            let first = peaks.prefix(Int(maxPeak.0)+1).firstIndex(where: { $0 >= magnitude*0.78 }) ?? Int(maxPeak.0)
            results.append(1000*(Double(lo+first)/rate-at))
        }
        results.sort()
        let spread = results[2]-results[0]
        guard spread <= 10, results[0] >= 0 else { throw weak }
        return Reading(ms: results[1], spread: spread)
    }
}

final class Microphone {
    private var box: OpaquePointer?
    private let rate: Double
    init(_ device: Endpoint) throws {
        guard device.mic else { throw AudioFailure("Connect BY-V20 or a USB microphone.") }
        rate = device.rate
        try HAL.checkPCM(device.object, HAL.input, rate: rate, channels: device.inputs)
        guard let mic = ASOpenMic(rate) else { throw Calibration.weak }
        box = mic
        try requireAudio(ASStartMic(mic,device.object), "Open \(device.name) microphone")
    }
    func finish(at origin: Double) throws -> ([Float],Double,Double) {
        guard let box else { throw Calibration.weak }
        ASStopMic(box)
        defer { close() }
        let n = Int(ASMicCount(box))
        guard n > 0, let src = ASMicSamples(box) else {
            throw AudioFailure("Microphone signal interrupted. Check the receiver and try again.")
        }
        return (Array(UnsafeBufferPointer(start:src,count:n)),rate,origin-ASMicTime(box))
    }
    func close() { if let box { ASCloseMic(box) }; box = nil }
    deinit { close() }
}
