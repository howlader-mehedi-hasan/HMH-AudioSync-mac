import Foundation
import CoreAudio

@main struct RouteCheck {
    static func main() {
        let speakersOnly=CommandLine.arguments.contains("--idle-speakers")
        let idle=speakersOnly || CommandLine.arguments.contains("--idle")
        let devices = HAL.devices().filter { d in
            guard d.speaker else { return false }
            if idle {
                return (d.kind == .builtIn || d.kind == .hdmi || (speakersOnly ? d.kind == .bluetooth : (d.kind == .virtual && d.name=="BlackHole 2ch")))
                    && !SystemOutput.inUse(d.object)
            }
            return d.kind != .virtual && d.kind != .aggregate
        }
        guard !devices.isEmpty else { print("Skipped: no eligible devices"); return }
        let initial = HAL.value(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, UInt32(0))
        do {
            let engine = try Engine(devices, systemAudio: false, separate: CommandLine.arguments.contains("--separate"))
            defer { engine.close() }
            let tones = !idle && CommandLine.arguments.contains("--tones")
            print("Outputs:", devices.map(\.name), engine.mode, engine.rate)
            Thread.sleep(forTimeInterval: 0.7)
            if tones {
                for i in devices.indices {
                    engine.set(i, gain: 0.20, delay: 0)
                    engine.ping(i)
                    Thread.sleep(forTimeInterval: 1.0)
                }
                engine.ping(-2)
            }
            Thread.sleep(forTimeInterval: 2)
            print("HAL rendered frames:", engine.frames)
            guard engine.frames.allSatisfy({$0 > 0}) else { throw AudioFailure("Output did not advance") }
        } catch { print(error.localizedDescription); exit(1) }
        print("Default output preserved:", initial == HAL.value(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, UInt32(0)))
    }
}
