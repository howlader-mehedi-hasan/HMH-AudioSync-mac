import CoreAudio
import ServiceManagement
import Foundation

// The real controller drives this sink without touching system audio, defaults or power state.
private final class Sink: Playback, MonitorPlayback {
    var monitorPeak: Float=0.2
    var monitorHealthy=true
    var inputDB=0.0
    func setMonitorGain(_ db:Double) { inputDB=db }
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
        precondition(!mac.speaker && mac.listed && loop.speaker && state([bt]) == .missing && state([loop]) == .available)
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
        let excluded = [mic,
                        device("Unplugged",builtIn,jack:JackState(terminal:kAudioStreamTerminalTypeHeadphones,plugged:false)),
                        device("Speakers",builtIn,jack:JackState(terminal:kAudioStreamTerminalTypeSpeaker,plugged:true)),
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
        let air=device("AirPlay",kAudioDeviceTransportTypeAirPlay)
        var aggregate=device("Studio",kAudioDeviceTransportTypeAggregate)
        aggregate.members=[bt.uid,hdmi.uid]
        var hidden=air
        hidden.hidden=true
        precondition(!hidden.listed && !hidden.speaker)
        precondition([air,aggregate,loop,internalOutput,device("Dock",0)].compactMap(\.kind)==[.airPlay,.aggregate,.virtual,.builtIn,.other])
        precondition(Endpoint.overlaps([aggregate,bt]) && !Endpoint.overlaps([aggregate,air]))
        var groupedMix=Mix()
        let inventory=[air,bt,aggregate,loop,hdmi]
        groupedMix.discover(inventory)
        groupedMix.choose(bt.uid,selected:true,devices:inventory)
        groupedMix.choose(air.uid,selected:true,devices:inventory)
        groupedMix.choose(aggregate.uid,selected:true,devices:inventory)
        precondition(groupedMix.defaultIDs==[air.uid,aggregate.uid])
        groupedMix.choose(hdmi.uid,selected:true,devices:inventory)
        precondition(groupedMix.defaultIDs==[air.uid,hdmi.uid])
        precondition(groupedMix.roomIDs(inventory,online:true).prefix(3).contains(hdmi.uid))
        groupedMix.rooms[1].alias="Bedroom"
        let renamed=Endpoint(uid:bt.uid,object:bt.object,name:"New Bluetooth name",transport:bt.transport,inputs:1,outputs:2,rate:44100,latency:123)
        groupedMix.discover([renamed])
        precondition(groupedMix.rooms[1].name==renamed.name && groupedMix.rooms[1].title=="Bedroom")
        print("PASS: group/member exclusivity, hardware first and renamed output preserves custom alias")
        precondition(internalOutput.uid != jack.uid && internalOutput.hardwareUID == jack.hardwareUID)
        var sorted=Mix()
        sorted.discover([bt,jack])
        sorted.rooms[1].selected=true
        sorted.discover([air,internalOutput,mac,hdmi,loop])
        let present=[air,internalOutput,mac,hdmi,loop]
        precondition(sorted.active(present).isEmpty)
        precondition(Set(sorted.roomIDs(present,online:true)) == Set([air.uid,internalOutput.uid,hdmi.uid,loop.uid]))
        precondition(Set(sorted.roomIDs(present,online:false)) == Set([bt.uid,jack.uid]))
        precondition(sorted.active([jack]) == [jack])
        print("PASS: online then offline, independent built-in and jack keys, AirPlay, virtual, aggregate conflict, hidden/self filtering")
        print("PASS: physical outputs, preferred channels and v1.0 migration")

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
        observe(0.25,0.1,0.05,"সিগন্যাল নেই")
        precondition(app.silentChecked.count==3 && app.advice.contains("সিগন্যাল নেই"))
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
        let captured=sink.snapshot.captured+512
        sink.snapshot=SignalSnapshot(captured:captured,frames:[captured],raw:[0,0.3,0],sources:[chrome.id,spotify.id])
        app.readMeters()
        let btRoom=app.mix.rooms.first(where:{ $0.id==bt.uid })!
        let savedMute=app.mix.muted
        app.mix.muted=false
        precondition(app.whySilent(btRoom).contains("Chrome") && app.whySilent(btRoom).contains(hdmi.name))
        let savedRooms=app.mix.rooms
        app.solo = .output(usb.uid)
        precondition(sink.settings[bt.uid]?.0==0 && app.whySilent(btRoom).contains("Solo"))
        app.solo=nil
        precondition(app.mix.rooms==savedRooms && sink.settings[bt.uid]?.0==app.mix.gain(btRoom))
        app.mix.muted=savedMute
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
        let preserved=app.mix.levels
        online += [internalOutput,loop,mac,air]
        app.refresh()
        var whole=app.mix
        whole.allAppsTogether=true
        let ids=Set([hdmi.uid,bt.uid,internalOutput.uid,loop.uid,air.uid])
        for i in whole.rooms.indices { whole.rooms[i].selected=ids.contains(whole.rooms[i].id) }
        app.mix=whole
        try await settle([bt,hdmi,internalOutput,loop,air])
        precondition(app.informationOnly == [mac] && !app.mix.hasRoutes && app.mix.hasSavedRoutes)
        let groupPlan=AppPlan(app.apps,levels:app.mix.inputMix.levels,meterAll:true)
        precondition(groupPlan.matrix(app.mix.inputMix,devices:app.active)==Array(repeating:1,count:15))
        let savedTogether=try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(app.mix))
        precondition(savedTogether.inputMix==app.mix.inputMix && savedTogether.levels==preserved)
        var empty=app.mix
        for i in empty.rooms.indices { empty.rooms[i].selected=false }
        app.mix=empty
        try await settle([])
        precondition(sink.parked && app.requested)
        app.mix.allAppsTogether=false
        try await settle([bt,usb,jack])
        precondition(app.mix.levels==preserved && app.mix.hasRoutes)
        print("PASS: five concurrent outputs, uncheck all holds silence, one group with saved app route restoration")
        app.stop()
        let monitorSink=Sink()
        var monitorDevices=[mic,hdmi,bt,loop,mac]
        let service=MonitorService(authorize:{true},open:{ source,outputs in
            precondition(source.hardwareUID==mic.hardwareUID)
            try monitorSink.connect(outputs,separate:true)
            return monitorSink
        })
        let listening=Controller(defaults:nil,inventory:{ monitorDevices },observe:false,monitor:service)
        precondition(!listening.monitorEnabled && listening.monitorInputs.contains(mic) && !listening.monitorInputs.contains(mac))
        precondition(!loop.canMonitor(to:[loop]) && !loop.canMonitor(to:[]) && !mic.canMonitor(to:[aggregate,bt]))
        precondition(mic.canMonitor(to:[bt,hdmi]) && bt.canMonitor(to:[bt]))
        listening.setMonitor(true)
        precondition(!listening.monitorEnabled)
        listening.selectInput(mic.hardwareUID)
        listening.mix.choose(bt.uid,selected:true,devices:monitorDevices)
        listening.mix.choose(hdmi.uid,selected:true,devices:monitorDevices)
        listening.mix.setApp("separate",AppLevel(outputs:[loop.uid]))
        listening.monitorDB=12
        listening.setMonitor(true)
        func waitForMonitor() async throws {
            for _ in 0..<200 {
                listening.pollMonitor()
                if listening.monitorReady { return }
                try await Task.sleep(nanoseconds:5_000_000)
            }
            preconditionFailure("Monitor did not open")
        }
        try await waitForMonitor()
        precondition(!listening.requested && listening.engine==nil && monitorSink.speakers==[hdmi,bt])
        precondition(monitorSink.inputDB == -12 && listening.monitorPeak==0.2)
        listening.monitorDB=6
        listening.mix.master=0.35
        precondition(monitorSink.inputDB==6 && monitorSink.settings[bt.uid]?.0==0.35)
        listening.mix.muted=true
        precondition(monitorSink.settings[hdmi.uid]?.0==0)
        listening.mix.choose(hdmi.uid,selected:false,devices:monitorDevices)
        precondition(!listening.monitorEnabled && monitorSink.closed)
        listening.setMonitor(true)
        try await waitForMonitor()
        monitorDevices.removeAll { $0==mic }
        listening.refresh()
        precondition(!listening.monitorEnabled && listening.chosenInput==nil && monitorSink.closed)
        monitorDevices.append(mic)
        listening.refresh()
        precondition(!listening.monitorEnabled && listening.chosenInput==mic)
        listening.setMonitor(true)
        try await waitForMonitor()
        listening.sleepNow()
        listening.wakeUp()
        precondition(!listening.monitorEnabled && monitorSink.closed)
        let denied=Controller(defaults:nil,inventory:{ [mic,bt] },observe:false,monitor:MonitorService(authorize:{false},open:{ _,_ in fatalError("Denied") }))
        denied.selectInput(mic.hardwareUID)
        denied.mix.choose(bt.uid,selected:true,devices:[bt])
        denied.setMonitor(true)
        for _ in 0..<50 where denied.monitorEnabled { try await Task.sleep(nanoseconds:2_000_000) }
        precondition(!denied.monitorEnabled && denied.monitorMessage != nil)
        print("PASS: Input Monitor opt-in, standby without taps, checked destinations only, safe gain, master, unplug, sleep, denial")
        let tools=Controller(defaults:nil,inventory:{ [bt,hdmi,jack] },observe:false)
        tools.setApps([chrome,spotify])
        tools.mix.discover([bt,hdmi,jack])
        tools.mix.choose(bt.uid,selected:true,devices:tools.connected)
        tools.mix.choose(hdmi.uid,selected:true,devices:tools.connected)
        tools.changeRoute(chrome,device:bt.uid)
        precondition(tools.mix.levels[chrome.id]?.outputs==[hdmi.uid])
        tools.changeRoute(chrome,device:hdmi.uid)
        precondition(tools.mix.levels[chrome.id]?.outputs==[])
        tools.undoRoute()
        precondition(tools.mix.levels[chrome.id]?.outputs==[hdmi.uid] && !tools.canUndoRoute)
        tools.changeRoute(chrome,device:nil)
        precondition(tools.mix.levels[chrome.id]==nil)
        tools.mix.setApp(spotify.id,AppLevel(outputs:[bt.uid],duck:.music))
        tools.mix.setApp(chrome.id,AppLevel(duck:.priority))
        let both=AppPlan([chrome,spotify],levels:tools.monitored.levels,meterAll:true)
        precondition(both.matrix(tools.monitored,devices:[bt,hdmi])==[0,2,3,0,2,0])
        tools.saveScene("Desk")
        let desk=tools.library.scenes[0]
        tools.mix.master=0.17
        tools.mix.muted=true
        try tools.mix.apply([bt.uid:125,hdmi.uid:29])
        tools.pin(chrome,to:jack.uid)
        tools.groupMode(true)
        precondition(tools.pendingGroup && tools.mix.allAppsTogether != true)
        tools.groupMode(true,confirmed:true)
        precondition(tools.mix.inputMix.levels[chrome.id]?.outputs==[jack.uid])
        precondition(both.matrix(tools.monitored,devices:[bt,hdmi])==[0,0,3,0,0,3])
        tools.assign(2,to:.scene(desk.id))
        tools.runShortcut(2)
        precondition(tools.mix.master==0.17 && tools.mix.muted && tools.mix.locks[chrome.id]==jack.uid)
        precondition(tools.mix.hasCalibration([bt,hdmi]) && tools.mix.levels[spotify.id]?.outputs==[bt.uid])
        let originalMix=tools.mix
        tools.solo = .app(spotify.id)
        precondition(both.matrix(tools.monitored,devices:[bt,hdmi,jack])==[0,0,3,0,0,0,0,0,0])
        tools.solo=nil
        precondition(tools.mix==originalMix)
        tools.favorite(spotify)
        tools.assign(1,to:.mute(spotify.id))
        tools.runShortcut(1)
        precondition(tools.clients.first?.id==spotify.id && tools.mix.levels[spotify.id]?.muted==true)
        tools.favorite(spotify)
        precondition(tools.library.shortcuts[1]==nil)
        tools.pin(chrome,to:nil)
        precondition(tools.mix.locks.isEmpty && tools.mix.levels[chrome.id]?.outputs==[jack.uid])
        let measurement=SyncMeasurement(date:Date(),mic:"input",values:[bt.uid:125,hdmi.uid:29])
        precondition(measurement.changed([bt]) && !measurement.changed([hdmi,bt]))
        tools.library.measurements=[measurement]
        let decoded=try JSONDecoder().decode(MixerLibrary.self,from:JSONEncoder().encode(tools.library))
        precondition(decoded==tools.library)
        tools.removeScene(desk.id)
        precondition(tools.library.shortcuts.isEmpty)
        tools.setLogin(true)
        precondition(!tools.loginRequested)
        var systemStatus=SMAppService.Status.notRegistered
        var registered=[Bool]()
        var refused=false
        let fakeLogin=LoginService(status:{systemStatus},request:{ enable in
            if refused { throw AudioFailure("Registration failed") }
            registered.append(enable)
            systemStatus=enable ? .requiresApproval:.notRegistered
        })
        let loginApp=Controller(defaults:nil,inventory:{ [] },observe:false,login:fakeLogin)
        precondition(registered.isEmpty)
        loginApp.setLogin(true)
        precondition(loginApp.loginStatus == .requiresApproval && loginApp.loginRequested)
        systemStatus = .enabled
        loginApp.refreshLogin()
        loginApp.setLogin(true)
        precondition(loginApp.loginStatus == .enabled && registered==[true])
        loginApp.setLogin(false)
        precondition(!loginApp.loginRequested && registered==[true,false])
        refused=true
        loginApp.setLogin(true)
        precondition(loginApp.loginError != nil && !loginApp.loginRequested)
        print("PASS: simulated Login Items approval, external change, unregistration and rejection")
        try await testLoginSync(bt,hdmi)
        print("PASS: routing grid, private lock, scenes, solo, duck roles, favorites, shortcuts and sync history")
        print("PASS: explicit unity routing, unplug/rejoin, no fallback, offline wake, app PID replacement and live switch")
        print("PASS: simulated unplug, same-UID speaker switch, saved-only rejoin, sleep/wake, held audio and stop")
    }

    @MainActor private static func testLoginSync(_ bt:Endpoint,_ display:Endpoint) async throws {
        let suite="AudioSync.test.login."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        var status=SMAppService.Status.enabled
        let login=LoginService(status:{status},request:{ status=$0 ? .enabled:.notRegistered })
        var devices=[display,bt]
        let sink=Sink()
        func launch() -> Controller {
            Controller(defaults:defaults,inventory:{devices},observe:false,login:login) { list,separate,_,_ in
                try sink.connect(list,separate:separate)
                return sink
            }
        }
        func check(_ app:Controller,_ expected:[Endpoint]) async throws {
            for _ in 0..<300 where app.busy { try await Task.sleep(nanoseconds:10_000_000) }
            precondition(app.requested && app.status=="Sync active" && app.error==nil)
            precondition(sink.speakers==expected && !app.monitorEnabled && app.phoneServer==nil)
        }
        let first=launch()
        precondition(!first.requested && !first.busy)
        var saved=first.mix
        saved.rooms[1].selected=true
        saved.master=0.5
        saved.rooms[1].volume=0.6
        defaults.set(try JSONEncoder().encode(saved),forKey:"AudioSync.mix")
        for state in [SMAppService.Status.notRegistered,.notFound,.requiresApproval] {
            status=state
            let standby=launch()
            precondition(!standby.requested && !standby.busy && standby.status=="Standby")
            status = .enabled
            standby.refreshLogin()
            precondition(!standby.requested)
        }
        status = .notRegistered
        let manual=launch()
        manual.toggle()
        try await check(manual,[bt])
        manual.stop()
        manual.setLogin(true)
        precondition(!manual.requested)
        print("PASS: disabled, unapproved or unconfigured login stays idle; manual start still works")

        let auto=launch()
        try await check(auto,[bt])
        precondition(sink.settings[bt.uid]?.0==0.3)
        auto.toggle()
        auto.refreshLogin()
        auto.refresh()
        auto.sleepNow()
        auto.wakeUp()
        precondition(!auto.requested && !auto.busy && sink.closed)
        print("PASS: approved login restores chosen output and gain once; Stop survives polling and wake")

        devices=[display]
        let late=launch()
        precondition(late.requested && !late.busy && late.status=="Waiting for outputs")
        late.sleepNow()
        late.wakeUp()
        precondition(!late.busy && sink.closed)
        devices.append(bt)
        late.refresh()
        try await check(late,[bt])
        late.stop()
        devices=[display]
        for cancelViaLogin in [true,false] {
            status = .enabled
            let waiting=launch()
            precondition(waiting.requested && !waiting.busy)
            if cancelViaLogin { waiting.setLogin(false) } else { waiting.stop() }
            devices.append(bt)
            waiting.refresh()
            precondition(!waiting.requested && !waiting.busy && sink.closed)
            devices=[display]
        }
        print("PASS: delayed Bluetooth, no fallback, cancel by disabling login or pressing Stop")

        saved.rooms[1].selected=false
        saved.setApp("player",AppLevel(outputs:[display.uid]))
        defaults.set(try JSONEncoder().encode(saved),forKey:"AudioSync.mix")
        let routed=launch()
        try await check(routed,[display])
        routed.stop()
        let denied=Controller(defaults:defaults,inventory:{ devices },observe:false,login:login) { _,_,_,_ in
            throw AudioFailure("Capture denied")
        }
        for _ in 0..<300 where denied.busy { try await Task.sleep(nanoseconds:10_000_000) }
        denied.refreshLogin()
        denied.refresh()
        precondition(!denied.requested && !denied.busy && denied.error != nil)
        print("PASS: app-only routes auto-start; capture failure returns to standby without a retry loop")
    }
}
