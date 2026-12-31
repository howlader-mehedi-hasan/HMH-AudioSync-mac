import Foundation

func endpoint(_ uid: String, _ latency: Double) -> Endpoint {
    Endpoint(uid:uid,object:42,name:uid=="3" ? "HS-05":"M4",transport: kAudioDeviceTransportTypeBluetooth,
             inputs:0,outputs:2,rate:44100,latency:latency)
}

@main struct SignalTests {
    static func main() throws {
        let chrome = AudioApp.Client(object:11,bundle:"com.google.Chrome",name:"Chrome",playing:false)
        let helper = AudioApp.Client(object:12,bundle:"com.google.Chrome.helper.renderer",name:"Chrome Helper",playing:true)
        let spotify = AudioApp.Client(object:13,bundle:"com.spotify.client",name:"Spotify",playing:true)
        let own = AudioApp.Client(object:14,bundle:"self",name:"Self",playing:true)
        let apps = AudioApp.grouped([chrome,helper,spotify,own],excluding:14)
        let metered=AppPlan(apps,levels:[:],meterAll:true)
        precondition(!metered.guarded && metered.exclusions(14)==[14,11,12,13])
        precondition(metered.matrix(InputMix(defaults:["speaker"],levels:[:]),devices:[endpoint("speaker",10)]) == [1,1,1])
        print("PASS: unity app meters group helpers, exclude self and keep residual playback")
        let four=["M4-A","M4-B","HDMI","Internal"].map { endpoint($0,20) }
        var legacyGroup=Mix()
        legacyGroup.discover(four)
        for i in legacyGroup.rooms.indices { legacyGroup.rooms[i].selected=true }
        legacyGroup.setApp(apps[0].id,AppLevel(volume:0.7,outputs:["M4-A","M4-B"]))
        legacyGroup.allAppsTogether=false
        func matrix(_ value:Mix) -> [UInt8] {
            AppPlan([apps[0]],levels:value.inputMix.levels,meterAll:true).matrix(value.inputMix,devices:four)
        }
        precondition(matrix(legacyGroup)==[0,1,0,1,0,0,0,0])
        var upgraded=legacyGroup
        upgraded.prepareForLaunch(four)
        precondition(matrix(upgraded)==Array(repeating:1,count:8))
        precondition(upgraded.inputMix.levels[apps[0].id]?.gain==0.7 && upgraded.levels==legacyGroup.levels)
        upgraded.allAppsTogether=false
        var restarted=try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(upgraded))
        restarted.prepareForLaunch(four)
        precondition(matrix(restarted)==matrix(legacyGroup))
        for targets:Set<String> in [[],["M4-A","unavailable"],["outside"]] {
            var special=legacyGroup
            special.setApp(apps[0].id,AppLevel(outputs:targets))
            special.prepareForLaunch(four)
            precondition(special.hasRoutes)
        }
        var missing=legacyGroup
        missing.prepareForLaunch(Array(four.dropFirst()))
        precondition(missing.hasRoutes)
        print("PASS: v2.4 two-of-four route reproduced, upgraded, restored once, silent and offline routes preserved")
        precondition(apps.count == 2 && apps[0].processes == [11,12] && apps[1].processes == [13])
        var fixture = Mix()
        fixture.setApp(apps[0].id, AppLevel(volume:0.4))
        fixture.setApp(apps[1].id, AppLevel(muted:true))
        precondition(AppPlan(apps,levels:fixture.levels).exclusions(14) == [14,11,12,13])
        let paused = AudioApp.grouped([chrome],excluding:14,keeping:Set(fixture.levels.keys))
        precondition(paused.count == 1 && paused[0].processes == [11])
        let remaining = AudioApp.grouped([chrome,spotify],excluding:14)
        precondition(AppPlan(remaining,levels:fixture.levels).exclusions(14) == [14,13])
        fixture.setApp(apps[1].id,AppLevel())
        precondition(AppPlan(apps,levels:fixture.levels).exclusions(14) == [14,11,12])
        let savedApps = try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(fixture))
        precondition(savedApps == fixture)
        print("PASS: Chrome helper and Spotify fixtures, self exclusion, close/rejoin and saved gain")
        var choice=AppLevel()
        choice.select("monitor")
        choice.select("speaker")
        choice.name="Chrome"
        fixture.setApp(apps[0].id,choice)
        let rerun=try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(fixture))
        precondition(rerun.explicitIDs==["monitor","speaker"] && rerun.appRows([]).first?.name=="Chrome")
        let devices=[endpoint("monitor",19),endpoint("speaker",123)]
        var routes=rerun
        routes.discover(devices)
        routes.rooms[1].selected=true
        let strict=AppPlan(apps,levels:routes.levels)
        precondition(strict.matrix(routes.inputMix,devices:devices)==[0,1,0, 0,1,1])
        let standby=AppPlan([],levels:routes.levels)
        precondition(standby.matrix(routes.inputMix,devices:devices)==[0,0])
        let original=AppPlan()
        precondition(original.matrix(routes.inputMix,devices:devices)==[0,0])
        routes.setApp(apps[0].id,AppLevel())
        precondition(original.matrix(routes.inputMix,devices:devices)==[0,1])
        print("PASS: guarded app isolation, simultaneous default group, no unassigned fallback during handoff")
        choice.select("monitor"); choice.select("speaker")
        precondition(choice.outputs == [] && choice.outputs != nil)
        choice.outputs=nil
        fixture.setApp(apps[0].id,choice)
        precondition(!fixture.hasRoutes)
        print("PASS: output chooser multi-select, stable saved IDs, closed rows, explicit silence and default reset")
        let all = [endpoint("1",123),endpoint("2",123),endpoint("3",94)]
        var m = Mix()
        m.discover(all)
        m.discover(all.reversed())
        precondition(m.rooms.count==3 && m.rooms[0].alias != m.rooms[1].alias && m.active(all).isEmpty)
        for i in m.rooms.indices { m.rooms[i].selected=true }
        precondition(m.active([all[1],all[0]]) == [all[0],all[1]])
        precondition(m.delays(all)["3"] == 29)
        m.master=0.5; m.rooms[1].volume=0.8
        precondition(m.gain(m.rooms[1])==0.4)
        m.muted=true
        precondition(m.gain(m.rooms[1])==0)
        m.muted=false
        try m.apply(["1":120,"2":160,"3":210])
        precondition(m.delays(all)==["1":90,"2":50,"3":0])
        m.rooms[1].manual=12
        precondition(m.delays(all)["2"]==12)
        let old=m
        do { try m.apply(["1":1,"2":1300]); fatalError("accepted impossible correction") } catch {}
        precondition(m==old)
        let restored = try JSONDecoder().decode(Mix.self,from:JSONEncoder().encode(m))
        precondition(restored==m)
        print("PASS: identity, saved group, reconnect, gain, mute, reported/measured/manual delays and persistence")
        for rate in [44100.0,48000.0] {
            var signal=[Float](repeating:0,count:Int(rate*5.7))
            let start=0.45
            func reject(_ samples: [Float]) {
                do { _=try Calibration.measure(samples,rate:rate,start:start); fatalError("accepted bad reading") } catch {}
            }
            reject(signal)
            var chirp=[Float](repeating:0,count:Int(rate*0.04))
            ASChirp(&chirp,UInt32(chirp.count),rate)
            var seed:UInt64=32
            for i in signal.indices {
                seed=seed &* 6364136223846793005 &+ 1
                signal[i] = (Float(seed>>32)/Float(UInt32.max)-0.5)*0.001
            }
            reject(signal)
            for k in 0..<3 {
                let pos=Int((start+1.7*Double(k)+0.213)*rate)
                for i in chirp.indices {
                    signal[pos+i]+=0.02*chirp[i]
                    signal[pos+i+600]+=0.006*chirp[i]
                }
            }
            let reading=try Calibration.measure(signal,rate:rate,start:start)
            precondition(abs(reading.ms-213)<1)
            print("PASS: \(Int(rate)) Hz noisy reflection, 213 ms injected, \(reading.ms) detected")
            signal.insert(contentsOf:repeatElement(Float(0),count:Int(rate*0.03)),at:Int(rate*3.5))
            reject(signal)
        }
        print("PASS: rejected silence, noise-only and inconsistent pulses")
    }
}
