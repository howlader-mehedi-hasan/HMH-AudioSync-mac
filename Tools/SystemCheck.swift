import Foundation
import CoreAudio
@main struct SystemCheck {
    static func main() {
        let keys=[kAudioHardwarePropertyDefaultInputDevice,kAudioHardwarePropertyDefaultOutputDevice,kAudioHardwarePropertyDefaultSystemOutputDevice]
        func defaults()->[UInt32] { keys.map { HAL.value(HAL.system,$0,UInt32(0)) } }
        let before=defaults()
        do {
            if CommandLine.arguments.dropFirst().elementsEqual(["--add"]) { try SystemOutput.add() }
            let devices=HAL.devices()
            let state=SystemOutput.inspect(devices)
            print("Status",state.label,"defaults unchanged",before==defaults())
            for d in devices where d.uid == SystemOutput.uid {
                print(d.name,"input",d.inputs,"output",d.outputs,"rate",d.rate,"excluded as speaker",!d.speaker)
                try HAL.checkPCM(d.object,HAL.output,rate:d.rate,channels:2)
            }
            guard state == .ready || state == .selected, before==defaults() else { exit(2) }
        } catch { print(error.localizedDescription); exit(1) }
    }
}
