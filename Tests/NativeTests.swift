import Foundation
import CoreAudio

private final class Port: MasterPort {
    let id: AudioObjectID=98
    var writes=0,closed=false
    func read()->MasterLevel? { closed ? nil:MasterLevel(volume:FixtureVolume(),muted:FixtureMuted()) }
    func write(volume:Float?,muted:Bool?) -> Bool {
        writes+=1
        if let volume { SetFixtureVolume(volume) }
        if let muted { SetFixtureMuted(muted) }
        return true
    }
    func close() { closed=true }
}

@main struct NativeTests {
    @MainActor static func main() {
        LoadDriverFixture(URL(fileURLWithPath:CommandLine.arguments[1]).path)
        let output=Endpoint(uid:SystemOutput.nativeUID,object:98,name:SystemOutput.name,transport:kAudioDeviceTransportTypeVirtual,inputs:0,outputs:2,rate:48000,latency:0)
        let bt=Endpoint(uid:"fixture",object:99,name:"Speaker",transport:kAudioDeviceTransportTypeBluetooth,inputs:0,outputs:2,rate:44100,latency:120)
        let app=Controller(defaults:nil,inventory:{ [output,bt] },observe:false)
        let port=Port()
        func pull() { app.bindMaster(98) { port } }
        precondition(app.connected == [bt] && app.informationOnly == [output])
        app.mix.rooms[0].volume=0.8
        pull()
        precondition(app.masterLinked && app.mix.master==0.5 && port.writes==0)
        precondition(abs(app.mix.gain(app.mix.rooms[0])-0.4)<1e-6)
        for i in (0...16).reversed() {
            let fraction=Float(i)/16
            SetFixtureVolume(fraction)
            pull()
            precondition(Float(app.mix.master)==fraction && port.writes==0)
        }
        SetFixtureMuted(true)
        pull()
        precondition(app.mix.muted && port.writes==0)
        app.mix.master=0.75
        precondition(FixtureVolume()==0.75 && FixtureMuted())
        app.mix.muted=false
        precondition(!FixtureMuted() && port.writes==2)
        let count=FixtureChanges()
        for _ in 0..<100 { pull() }
        precondition(FixtureChanges()==count && port.writes==2)
        precondition(abs(app.mix.gain(app.mix.rooms[0])-0.60)<0.00001)
        app.bindMaster(nil) { nil }
        app.mix.master=0.3
        precondition(port.closed && !app.masterLinked && FixtureVolume()==0.75)
        let next=Port()
        app.bindMaster(98) { next }
        precondition(app.masterLinked && app.mix.master==0.75 && next.writes==0)
        app.sleepNow()
        precondition(next.closed && !app.masterLinked)
        print("PASS: real plug-in to mixer via test host, 17 steps, reverse writes, mute, no echo, room ratio, detach/rejoin/sleep")
    }
}
