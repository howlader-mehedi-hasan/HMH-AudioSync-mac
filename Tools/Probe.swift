import Foundation
import CoreAudio
@main struct Probe {
    static func main() throws {
        if CommandLine.arguments.contains("--apps") {
            let apps = AudioApp.live()
            print("Active audio apps:", apps.count, "Grouped processes:", apps.reduce(0) { $0+$1.processes.count })
        }
        let all = HAL.devices()
        for d in all where d.speaker || d.mic || d.outputs > 0 {
            print("\(d.name) | \(d.inputs) in, \(d.outputs) out | \(Int(d.rate)) Hz | reported \(Int(d.latency)) ms | output: \(d.kind?.rawValue ?? "excluded")")
            if d.speaker {
                do {
                    try HAL.checkPCM(d.object,HAL.output,rate:d.rate,channels:d.outputs)
                    print("  PCM format supported, channels:", d.pair.map { $0+1 })
                } catch { print("  Format check failed:",error.localizedDescription) }
            }
        }
        print("Eligible outputs: \(all.filter(\.speaker).count) | BY-V20: \(all.contains { $0.name == "BY-V20" && $0.mic })")
        print("Self exclusion available:", try HAL.ourProcess() != 0)
        let speakers = all.filter(\.speaker)
        if CommandLine.arguments.contains("--group"), speakers.count > 1 {
            do {
                let group = try PrivateDevice.outputs(speakers)
                print("Verified private device, distinct output channels:", HAL.channels(group.id, HAL.output))
            } catch { print("Aggregate unavailable:", error.localizedDescription) }
        }
    }
}
