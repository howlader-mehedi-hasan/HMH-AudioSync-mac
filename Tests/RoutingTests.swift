import CoreAudio
import Foundation

// The real controller drives this sink without touching system audio, defaults or power state.
private final class Sink: Playback {
    var snapshot=SignalSnapshot()
    var speakers: [Endpoint] = []
    var rate = 48000.0, level = Float(0.1)
    var captured: UInt64 = 0
    var frames: [UInt64] { captured += 1; return [captured] }
    var resets: UInt32 = 0
    var mode = "Simulated", sending = Set<String>()
    var independent = false, routeChanged = false, parked = false, closed = false
    var settings: [String:(Double,Double)] = [:]
    var tones=[String:Tone]()
    var failNext = false
    func connect(_ devices: [Endpoint], separate: Bool) throws {
        if failNext { failNext = false; throw AudioFailure("Device changed") }
        speakers = devices
        settings.removeAll()
        tones.removeAll()
        parked = false
        closed = false
        routeChanged = false
    }
    func set(_ index: Int, gain: Double, delay: Double) {
        settings[speakers[index].uid] = (gain,delay)
    }
    func setTone(_ index: Int, tone: Tone) { tones[speakers[index].uid]=tone }
    func ping(_ index: Int, when: Double, count: Int, delayed: Bool) {}
    func calibration(_ enabled: Bool) {}
    func park() { speakers = []; parked = true }
    func close() { speakers = []; closed = true }
}

@main struct RoutingTests {
    @MainActor static func main() async throws {
        func device(_ uid: String, _ transport: UInt32, _ n: Int = 2, jack: JackState = JackState()) -> Endpoint {
            Endpoint(uid:uid, object:20, name:uid, transport:transport, inputs:1, outputs:n,
                     rate:uid == "BT" ? 44100 : 48000, latency:uid == "BT" ? 123 : 19, jack:jack)
        }
        let bt = device("BT",kAudioDeviceTransportTypeBluetooth)
        let loop=Endpoint(uid:"loop",object:88,name:"BlackHole 2ch",transport:kAudioDeviceTransportTypeVirtual,inputs:2,outputs:2,rate:48000,latency:0)
        let mac=Endpoint(uid:SystemOutput.uid,object:89,name:SystemOutput.name,transport:kAudioDeviceTransportTypeAggregate,inputs:2,outputs:2,rate:48000,latency:0)
        func state(_ all:[Endpoint],_ selected:UInt32=0,_ members:[String]=["loop"],_ eligible:Bool=true) -> SystemOutput.State {
            SystemOutput.assess(all,current:selected,members:members,selectable:eligible)
        }
        precondition(!mac.speaker && !loop.speaker && state([bt]) == .missing && state([loop]) == .available)
        precondition(state([loop,mac]) == .ready && state([loop,mac],89) == .selected)
        precondition(state([mac]) == .offline && state([loop,mac],0,["loop"],false) == .offline)
        precondition(state([loop,mac],0,["BT"]) == .conflict)
        print("PASS: system output readiness, selection, missing backing, modified aggregate, no self-routing")
        var hdmi = device("Display",kAudioDeviceTransportTypeHDMI,8)
        hdmi.stereo = [5,3]
        precondition(hdmi.pair == [4,2])
        hdmi.stereo = [1,9]
        precondition(hdmi.pair == [0,1])
        let dp = device("Screen",kAudioDeviceTransportTypeDisplayPort)
        let usb = device("USB",kAudioDeviceTransportTypeUSB,1)
        let mic = device("BY-V20",kAudioDeviceTransportTypeUSB,0)
        let builtIn = kAudioDeviceTransportTypeBuiltIn
        let jack = device("Port",builtIn,jack:JackState(source:0x6864706e, plugged:true))
        let line = device("Line",builtIn,jack:JackState(terminal:kAudioStreamTerminalTypeLine))
        let internalOutput = device("Port",builtIn,jack:JackState(source:0x6973706b,terminal:kAudioStreamTerminalTypeHeadphones))
        precondition(jack.supportsHeadphones && bt.supportsHeadphones)
        precondition(!usb.supportsHeadphones && !dp.supportsHeadphones && !hdmi.supportsHeadphones)
        precondition(device("DAC",kAudioDeviceTransportTypeUSB).supportsHeadphones)
        let candidates = [bt,hdmi,dp,usb,jack,line]
        let excluded = [mic,internalOutput,device("Headphones",builtIn),
                        device("Unplugged",builtIn,jack:JackState(terminal:kAudioStreamTerminalTypeHeadphones,plugged:false)),
                        device("Speakers",builtIn,jack:JackState(terminal:kAudioStreamTerminalTypeSpeaker,plugged:true)),
                        device("BlackHole",kAudioDeviceTransportTypeVirtual),
                        device("Aggregate",kAudioDeviceTransportTypeAggregate),
                        device("site.howlader.AudioSync.fake",kAudioDeviceTransportTypeUSB)]
        precondition(candidates.compactMap(\.kind) == [.bluetooth,.hdmi,.display,.usb,.wired,.wired])
        precondition(excluded.allSatisfy { !$0.speaker } && mic.mic)
        for d in candidates {
            var mix = Mix()
            mix.discover([d])
            precondition(mix.active([d]).isEmpty)
            mix.rooms[0].selected = true
            precondition(mix.active([d]) == [d])
            precondition(mix.active(excluded).isEmpty)
        }
        let legacy = #"{"master":0.42,"muted":false,"rooms":[{"id":"BT","name":"M4","alias":"Bedroom","volume":0.7,"selected":true,"muted":false,"manual":12}]}"#
        var old = try JSONDecoder().decode(Mix.self,from:Data(legacy.utf8))
        old.discover(candidates)
        precondition(old.active(candidates) == [bt] && old.rooms[0].title == "Bedroom")
        precondition(old.master == 0.42 && old.delays([bt])["BT"] == 12)
        print("PASS: physical outputs alone, virtual/self/internal rejection, preferred channels and v1.0 migration")

        var online = [bt,hdmi,usb,jack] + [mic]
        let sink = Sink()
        let app = Controller(defaults:nil,inventory:{ online },observe:false) { devices,separate,_,_ in
            try sink.connect(devices,separate:separate)
            return sink
        }
        func settle(_ expecting: [Endpoint]) async throws {
            for _ in 0..<300 where app.busy { try await Task.sleep(nanoseconds:10_000_000) }
            precondition(!app.busy && app.error == nil && sink.speakers == expecting)
        }
        precondition(app.status == "Standby" && app.mic == mic && app.connected.count == 4)
        precondition(app.tab == "Guide" && app.guideStep == 0 && app.advice.contains("Start Sync"))
        for i in app.mix.rooms.indices { app.mix.rooms[i].selected = true }
        app.toggle()
        try await settle([bt,hdmi,usb,jack])
        sink.snapshot.errors=1
        app.readMeters()
        precondition(app.advice.contains("ফরম্যাট"))
        func observe(_ peak:Float, _ mix:Float, _ output:Float, _ hint:String) {
            let next=sink.snapshot.captured+512
            sink.snapshot=SignalSnapshot(captured:next,frames:[next],raw:[0,peak],sources:["demo"],mix:mix,rendered:["BT":output])
            app.readMeters()
            precondition(app.advice.contains(hint))
        }
        observe(0,0,0,"Permission")
        observe(0.25,0,0,"Apps")
        observe(0.25,0.1,0,"ভলিউম")
        observe(0.25,0.1,0.05,"বাফারে")
        precondition(app.inputPeak("demo")==0.25 && app.inputPeak("missing")==nil)
        app.readMeters()
        precondition(app.stalled && app.advice.contains("Re-Sync"))
        app.rebuild(forceCapture:true)
        try await settle([bt,hdmi,usb,jack])
        precondition(!app.stalled && app.signals == SignalSnapshot())
        for field in [\Tone.boost,\Tone.bass,\Tone.balance,\Tone.bands[5]] {
            var tone=Tone()
            tone[keyPath:field]=0.5
            app.mix.tone=tone.edited(from:Tone())
            precondition(sink.tones["BT"]?.enabled == true)
            app.mix.tone=tone.edited(from:app.mix.tone!)
            precondition(sink.tones["BT"]?.enabled == false)
        }
        app.mix.tone=nil
        print("PASS: guide entry, input/mix/output diagnostics, format and stall recovery, slider activation and explicit bypass")
        app.mix.master = 0.5
        for i in app.mix.rooms.indices {
            let uid = app.mix.rooms[i].id
            app.mix.rooms[i].volume = 0.6
            precondition(sink.settings[uid]?.0 == 0.3)
            app.mix.rooms[i].muted = true
            precondition(sink.settings[uid]?.0 == 0)
            app.mix.rooms[i].muted = false
            app.mix.rooms[i].manual = 42
            precondition(sink.settings[uid]?.1 == 42)
            app.mix.rooms[i].manual = nil
            precondition(sink.settings[uid]?.1 == (uid == "BT" ? 0 : 104))
        }
        app.mix.muted = true
        precondition(sink.settings.values.allSatisfy { $0.0 == 0 })
        app.mix.muted = false
        try app.mix.apply(["BT":134,"Display":33,"USB":54,"Port":51])
        let before = app.mix.delays(app.active)
        var global=Tone()
        global.apply(.music)
        app.mix.tone=global
        for (i,profile) in Profile.allCases.enumerated() {
            var t=Tone()
            t.apply(profile)
            t.balance=Double(i)/4-0.5
            app.mix.rooms[i].tone=t
            precondition(sink.tones[app.mix.rooms[i].id]?.profile == profile)
        }
        app.mix.rooms[3].tone?.spatial = 0.6
        precondition(sink.tones["Port"]?.spatial == 0.6 && sink.tones["Display"]?.spatial == nil)
        let controls = sink.tones
        app.mix.bypassAll=true
        precondition(sink.tones.values.allSatisfy { !$0.enabled })
        app.mix.bypassAll=false
        precondition(sink.tones==controls && app.mix.delays(app.active)==before && app.calibrated)
        let restored = try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(app.mix))
        precondition(restored == app.mix)
        print("PASS: mixed controller settings, per-output gain/mute/delay/reset, master and saved routing")
        online = [internalOutput,usb,bt,dp]
        app.refresh()
        try await settle([bt,usb])
        online = [jack,hdmi,usb,dp,bt]
        app.refresh()
        try await settle([bt,hdmi,usb,jack])
        precondition(sink.tones==controls && before==app.mix.delays(app.active) && app.calibrated)
        print("PASS: four profiles, saved balance, bypass, reconnect, unchanged measured delays")
        app.sleepNow()
        precondition(sink.closed && app.requested && app.engine == nil)
        online = [jack,dp]
        app.wakeUp()
        try await settle([jack])
        sink.routeChanged = true
        app.refresh()
        try await settle([jack])
        precondition(!sink.routeChanged)
        // Change the simulated inventory during the controller's reconnect debounce.
        sink.failNext = true
        app.rebuild()
        online = [internalOutput,dp]
        try await settle([])
        precondition(sink.parked && !sink.closed && app.requested && app.engine == nil)
        online = [jack,dp]
        app.refresh()
        try await settle([jack])
        online = [internalOutput]
        app.refresh()
        app.stop()
        precondition(sink.closed && !app.requested && app.status == "Standby")
        precondition(app.signals == SignalSnapshot() && !app.stalled)
        var routes=app.mix
        for i in routes.rooms.indices { routes.rooms[i].selected=false }
        let chrome=AudioApp(id:"com.google.chrome",name:"Chrome",processes:[40])
        let spotify=AudioApp(id:"com.spotify.client",name:"Spotify",processes:[41])
        routes.setApp(chrome.id,AppLevel(outputs:[hdmi.uid]))
        routes.setApp(spotify.id,AppLevel(outputs:[bt.uid,usb.uid]))
        app.mix=routes
        app.setApps([chrome,spotify])
        online=[bt,hdmi,usb,dp]
        app.refresh()
        app.toggle()
        try await settle([bt,hdmi,usb])
        online=[bt,usb,dp]
        app.refresh()
        try await settle([bt,usb])
        let guarded=AppPlan(app.apps,levels:app.mix.levels)
        precondition(guarded.guarded && guarded.matrix(app.mix.inputMix,devices:app.active)==[0,0,1,0,0,1])
        online=[dp]
        app.refresh()
        try await settle([])
        precondition(app.requested && sink.parked && !sink.closed)
        app.sleepNow()
        app.wakeUp()
        try await settle([])
        precondition(app.requested && sink.parked && !sink.closed)
        let reopened=AudioApp(id:chrome.id,name:chrome.name,processes:[99])
        app.setApps([reopened,spotify])
        online=[hdmi,bt,usb,dp]
        app.refresh()
        try await settle([bt,hdmi,usb])
        let restarted=AppPlan(app.apps,levels:app.mix.levels)
        precondition(restarted.exclusions(5)==[5,99,41])
        precondition(restarted.matrix(app.mix.inputMix,devices:app.active)==[0,0,1,0,1,0,0,0,1])
        app.mix.setApp(chrome.id,AppLevel(outputs:[jack.uid]))
        try await settle([bt,usb])
        online.append(jack)
        app.refresh()
        try await settle([bt,usb,jack])
        app.stop()
        print("PASS: explicit unity routing, unplug/rejoin, no fallback, offline wake, app PID replacement and live switch")
        print("PASS: simulated unplug, same-UID speaker switch, saved-only rejoin, sleep/wake, held audio and stop")
    }
}
