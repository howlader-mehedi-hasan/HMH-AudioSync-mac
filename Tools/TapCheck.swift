import Foundation
import AppKit
import CoreAudio

// This diagnostic never creates a global tap. It targets only its own test children.
// No default writes, microphones or audio files. --clocks uses silent hardware callbacks.
@main struct TapCheck {
    static func main() {
        do { try run() } catch { print("CHECK UNAVAILABLE:",error.localizedDescription); exit(1) }
    }
    static func run() throws {
        let def=HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0))
        let alerts=HAL.value(HAL.system,kAudioHardwarePropertyDefaultSystemOutputDevice,UInt32(0))
        let devices=HAL.devices()
        let args=CommandLine.arguments
        let useSystem=args.contains("--system")
        let pidSet=Set(NSRunningApplication.runningApplications(withBundleIdentifier:"site.howlader.AudioSync").map(\.processIdentifier))
        guard !HAL.ids(HAL.system,kAudioHardwarePropertyProcessObjectList).contains(where:{ id in
            pidSet.contains(HAL.value(id,kAudioProcessPropertyPID,Int32(0))) &&
            (HAL.value(id,kAudioProcessPropertyIsRunningInput,UInt32(0)) != 0 || HAL.value(id,kAudioProcessPropertyIsRunningOutput,UInt32(0)) != 0)
        }) else {
            throw AudioFailure("Quit AudioSync before this isolated test.")
        }
        if useSystem && SystemOutput.inspect(devices) != .ready { throw AudioFailure("System test output unavailable.") }
        guard let backing=SystemOutput.backing(devices),
              let sink=useSystem ? devices.first(where:{$0.uid==SystemOutput.uid}) : Optional(backing),
              sink.object != def, sink.object != alerts, sink.outputs==2 else { throw AudioFailure("Need an existing, non-default virtual test sink.") }
        if args.count>1 && ["--left","--right"].contains(args[1]) {
            var token: AudioDeviceIOProcID?
            let channel=args[1]=="--left" ? 0 : 1
            let silent=args.contains("--silent-source")
            let state=UnsafeMutablePointer<UInt64>.allocate(capacity:1)
            state.initialize(to:0)
            defer { state.deallocate() }
            let rate=sink.rate
            try HAL.checkPCM(sink.object,HAL.output,rate:rate,channels:2)
            try requireAudio(AudioDeviceCreateIOProcIDWithBlock(&token,sink.object,nil) { _,_,_,out,_ in
                var ch=0
                for buffer in UnsafeMutableAudioBufferListPointer(out) {
                    let count=Int(buffer.mDataByteSize/4)
                    let width=Int(buffer.mNumberChannels)
                    if let ptr=buffer.mData?.assumingMemoryBound(to:Float.self) {
                        for i in 0..<count {
                            ptr[i]=0
                            if ch+i%width==channel && !silent {
                                ptr[i]=0.008*Float(sin(2*Double.pi*Double(state.pointee)*1000/rate))
                                state.pointee+=1
                            }
                        }
                    }
                    ch+=width
                }
            },"Open virtual test generator")
            defer { AudioDeviceDestroyIOProcID(sink.object,token!) }
            try requireAudio(AudioDeviceStart(sink.object,token),"Start virtual test generator")
            Thread.sleep(forTimeInterval:10)
            AudioDeviceStop(sink.object,token)
            return
        }
        guard !SystemOutput.inUse(backing.object), !SystemOutput.inUse(sink.object) else { throw AudioFailure("Test sink is busy.") }
        var children=[Process](), taps=[AudioObjectID](), uids=[String]()
        defer {
            for id in taps { AudioHardwareDestroyProcessTap(id) }
            for p in children where p.isRunning { p.terminate() }
            print("Default unchanged:",def==HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0)))
        }
        for option in ["--left","--right"] {
            let child=Process()
            child.executableURL=URL(fileURLWithPath:args[0])
            child.arguments=useSystem ? [option,"--system"]:[option]
            if args.contains("--clocks") && option=="--left" { child.arguments?.append("--silent-source") }
            try child.run()
            children.append(child)
        }
        Thread.sleep(forTimeInterval:0.6)
        for child in children {
            guard child.isRunning, let id=HAL.ids(HAL.system,kAudioHardwarePropertyProcessObjectList).first(where:{
                HAL.value($0,kAudioProcessPropertyPID,Int32(0))==child.processIdentifier &&
                HAL.value($0,kAudioProcessPropertyIsRunningOutput,UInt32(0))==1
            }) else { throw AudioFailure("Test child is not producing audio.") }
            let d=CATapDescription(stereoMixdownOfProcesses:[id])
            d.uuid=UUID()
            d.name="AudioSync private fixture"
            d.isPrivate=true
            d.muteBehavior = .mutedWhenTapped
            if #available(macOS 26, *) { d.isProcessRestoreEnabled=false }
            var tap=AudioObjectID(0)
            try requireAudio(AudioHardwareCreateProcessTap(d,&tap),"Create isolated tap")
            taps.append(tap)
            let uid=HAL.string(tap,kAudioTapPropertyUID) ?? d.uuid.uuidString
            uids.append(uid)
            let fmt=HAL.value(tap,kAudioTapPropertyFormat,AudioStreamBasicDescription())
            let desc: Unmanaged<CATapDescription>?=HAL.value(tap,kAudioTapPropertyDescription,Optional<Unmanaged<CATapDescription>>.none)
            let readback=desc?.takeRetainedValue()
            print("Tap",taps.count,"Hz",fmt.mSampleRate,"channels",fmt.mChannelsPerFrame,"mute when read",readback?.muteBehavior == .mutedWhenTapped)
        }
        let subs:[[String:Any]]=uids.map { [kAudioSubTapUIDKey:$0,kAudioSubTapDriftCompensationKey:true] }
        let agg=try PrivateDevice([kAudioAggregateDeviceTapListKey:subs,kAudioAggregateDeviceTapAutoStartKey:false])
        defer { withExtendedLifetime(agg) {} }
        Thread.sleep(forTimeInterval:0.4)
        let order: Unmanaged<CFArray>?=HAL.value(agg.id,kAudioAggregateDevicePropertyTapList,Optional<Unmanaged<CFArray>>.none)
        let keys=order?.takeRetainedValue() as? [String] ?? []
        let sr=HAL.value(agg.id,kAudioDevicePropertyNominalSampleRate,0.0)
        print("Tap order",keys.map { uids.firstIndex(of:$0) ?? -1 },"subtaps",HAL.ids(agg.id,kAudioAggregateDevicePropertySubTapList).count,"rate",sr)
        for fmt in HAL.streams(agg.id,HAL.input) { print("stream",fmt.mSampleRate,fmt.mChannelsPerFrame,fmt.mBitsPerChannel,fmt.mBytesPerFrame,fmt.mFormatFlags) }
        try HAL.checkPCM(agg.id,HAL.input,rate:sr,channels:4)
        if args.contains("--clocks") {
            guard keys.map({$0.lowercased()}) == uids.map({$0.lowercased()}) else { throw AudioFailure("Tap order changed") }
            try checkClocks(agg.id,sr,devices)
            return
        }
        let bus=ASCreate(sr,2)!
        defer { ASDestroy(bus) }
        let input=ASInput(bus)!
        defer { ASClose(input) }
        ASPrepareInput(input,1,false)
        ASRouting(input,2,[1,0,0,1])
        try requireAudio(ASStart(input,agg.id),"Start isolated tap")
        Thread.sleep(forTimeInterval:0.6)
        print("Input frames",ASFrames(input),"signal",ASLevel(bus))
        guard keys.map({ $0.lowercased() }) == uids.map({ $0.lowercased() }) else { throw AudioFailure("Unexpected tap order") }
        guard ASFrames(input)>0 && ASLevel(bus)>0.00001 else { throw AudioFailure("Capture silent. Check permission for diagnostic host.") }
        guard let route=ASOutput(bus,48000,0,2,[2,2]) else { throw AudioFailure("Output") }
        defer { ASClose(route) }
        func samples(_ label:String) -> [Float] {
            Thread.sleep(forTimeInterval:0.23)
            var levels=[Float](repeating:0,count:4)
            measureStereo(route,&levels)
            print(label,levels,"raw",ASRawPeak(input,0),ASRawPeak(input,1),"format errors",ASFormatErrors(input))
            return levels
        }
        ASSet(bus,0,1,0); ASSet(bus,1,1,0)
        let first=samples("Isolated")
        ASAppGain(input,0,0.25)
        ASSet(bus,0,0.5,0)
        let lower=samples("Output 50%, app 25%")
        var bands=[Float](repeating:0,count:10)
        bands[5]=6
        ASSetTone(bus,0,48000,true,0,0,bands,0,false,0)
        ASAppGain(input,0,0)
        let eq=samples("EQ +6 dB, app muted")
        ASRouting(input,2,[0,1,1,0])
        ASAppGain(input,0,1)
        let switched=samples("Switched")
        guard first[0]>0.005,first[3]>0.005,first[1]<0.00001,first[2]<0.00001,
              abs(lower[0]/first[0]-0.5)<0.03,abs(lower[3]/first[3]-0.25)<0.03,
              abs(eq[0]/lower[0]-2)<0.06,eq[3]<0.00001,switched[0]<0.00001,switched[3]<0.00001,
              switched[1]>0.005,switched[2]>0.005,ASEffectsActive(bus,0),!ASEffectsActive(bus,1)
        else { throw AudioFailure("Signal path mismatch") }
        print("PASS: real isolated Core Audio sources through production renderer. System output:",useSystem)
    }

    static func checkClocks(_ source:AudioObjectID, _ rate:Double, _ devices:[Endpoint]) throws {
        let selected=devices.filter { $0.outputs==2 && [.bluetooth,.builtIn,.hdmi].contains($0.kind) }
        guard selected.contains(where:{$0.kind == .bluetooth}), selected.contains(where:{$0.kind != .bluetooth}) else {
            throw AudioFailure("Connect Bluetooth and another stereo output")
        }
        var mix=Mix()
        mix.discover(selected)
        mix.master=1
        for i in mix.rooms.indices { mix.rooms[i].selected=true }
        mix.setApp("fixture",AppLevel(outputs:Set(selected.filter{$0.kind == .bluetooth}.map(\.uid))))
        mix.allAppsTogether=false
        let count=UInt32(selected.count)
        let bus=ASCreate(rate,count)!
        defer { ASDestroy(bus) }
        let input=ASInput(bus)!
        defer { ASClose(input) }
        ASPrepareInput(input,1,false)
        let apps=[AudioApp(id:"fixture",name:"Generated",processes:[1])]
        func publish() {
            let plan=AppPlan(apps,levels:mix.inputMix.levels,meterAll:true)
            ASRouting(input,count,plan.matrix(mix.inputMix,devices:selected))
        }
        publish()
        try requireAudio(ASStart(input,source),"Open isolated test taps")
        var routes=[OpaquePointer]()
        defer { for route in routes { ASClose(route) } }
        for (i,d) in selected.enumerated() {
            try HAL.checkPCM(d.object,HAL.output,rate:d.rate,channels:2)
            let route=ASOutput(bus,d.rate,UInt32(i),1,[2])!
            routes.append(route)
            ASSet(bus,UInt32(i),1,mix.delays(selected)[d.uid] ?? 0)
            try requireAudio(startSilentMeter(route,d.object),"Open silent clock "+d.name)
        }
        func sample(_ stage:String) throws {
            let previous=routes.map { ASFrames($0) }
            Thread.sleep(forTimeInterval:1.15)
            let values=selected.indices.map { ASOutputPeak(bus,UInt32($0)) }
            guard ASRawPeak(input,0)==0,ASRawPeak(input,1)>0.005,ASFormatErrors(input)==0 else {
                throw AudioFailure("Expected only the isolated app source")
            }
            print(stage,"outputs",selected.map(\.name),"peaks",values,"frame deltas",routes.enumerated().map { ASFrames($0.element)-previous[$0.offset] })
            for (i,d) in selected.enumerated() {
                let expected=mix.allAppsTogether==true || d.kind == .bluetooth
                guard ASFrames(routes[i])>previous[i],expected ? values[i]>0.005 : values[i]<0.00001 else { throw AudioFailure("Mismatch on "+d.name) }
            }
        }
        try sample("App route")
        mix.prepareForLaunch(devices)
        guard mix.allAppsTogether==true else { throw AudioFailure("Checked group did not take over") }
        publish()
        try sample("Checked group")
        mix.allAppsTogether=false
        publish()
        try sample("Restored route")
        print("PASS: real callbacks, isolated taps, test data in scratch only")
    }
}
