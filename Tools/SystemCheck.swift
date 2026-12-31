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
            if let native=devices.first(where:{$0.uid==SystemOutput.nativeUID}) {
                func writable(_ selector:UInt32)->Bool {
                    var a=HAL.address(selector,HAL.output), result:DarwinBoolean=false
                    return AudioObjectIsPropertySettable(native.object,&a,&result)==0 && result.boolValue
                }
                try HAL.checkPCM(native.object,HAL.output,rate:48000,channels:2)
                let volume=writable(kAudioDevicePropertyVolumeScalar)
                let mute=writable(kAudioDevicePropertyMute)
                print("Native driver · default",native.object==before[1],"volume",volume,"mute",mute,"defaults unchanged",before==defaults())
                guard volume && mute && before==defaults() && !native.speaker else { exit(2) }
                return
            }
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
