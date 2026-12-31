import CoreAudio
import Foundation

// A port change can reuse the same device ID. Silence the render callback on
// notification, without waiting for the picker refresh or querying HAL in audio I/O.
private final class JackWatch {
    private let queue = DispatchQueue(label:"site.howlader.AudioSync.jack")
    private final class Gate { var route: OpaquePointer? }
    private let gate = Gate()
    private var watched: [(AudioObjectID, AudioObjectPropertyAddress)] = []
    private lazy var invalidate: AudioObjectPropertyListenerBlock = { [gate] _,_ in
        if let route = gate.route { ASInvalidate(route) }
    }
    init(_ device: Endpoint, route: OpaquePointer) throws {
        gate.route = route
        let id = device.object
        var keys = [(id, HAL.address(kAudioDevicePropertyDeviceIsAlive)),
                    (id, HAL.address(kAudioDevicePropertyDataSource, HAL.output)),
                    (id, HAL.address(kAudioDevicePropertyJackIsConnected, HAL.output)),
                    (id, HAL.address(kAudioDevicePropertyStreams, HAL.output))]
        for stream in HAL.ids(id,kAudioDevicePropertyStreams,HAL.output) {
            keys.append((stream,HAL.address(kAudioStreamPropertyTerminalType)))
        }
        for (object, key) in keys {
            var address = key
            guard AudioObjectHasProperty(object,&address) else { continue }
            try requireAudio(AudioObjectAddPropertyListenerBlock(object,&address,queue,invalidate),
                             "Monitor headphone output")
            watched.append((object,key))
        }
        guard let current = HAL.device(id), current.uid == device.uid, current.kind == device.kind,
              current.jack == device.jack else { throw AudioFailure("Headphone output changed. Reconnect and retry.") }
    }
    func stop() {
        for (object,key) in watched {
            var address = key
            AudioObjectRemovePropertyListenerBlock(object,&address,queue,invalidate)
        }
        watched.removeAll()
        queue.sync { gate.route = nil }
    }
    deinit { if !watched.isEmpty { stop() } }
}

struct SignalSnapshot: Equatable {
    var captured: UInt64=0
    var frames: [UInt64]=[]
    var raw: [Float]=[]
    var sources: [String]=[]
    var mix: Float=0
    var rendered: [String:Float]=[:]
    var effects: Set<String>=[]
    var contributions: [String:Set<String>]=[:]
    var ducking: Set<String>=[]
    var errors: UInt32=0
    var resets: UInt32=0
    var strongest: Float { raw.max() ?? 0 }
    var output: Float { rendered.values.max() ?? 0 }
}

protocol MonitorPlayback: AnyObject {
    var monitorPeak: Float { get }
    var monitorHealthy: Bool { get }
    var captured: UInt64 { get }
    var frames: [UInt64] { get }
    func setMonitorGain(_ db:Double)
    func set(_ index:Int,gain:Double,delay:Double)
    func close()
}

final class Engine: MonitorPlayback {
    private var monitorRoute:OpaquePointer?
    var monitorPeak:Float { monitorRoute.map { ASRawPeak($0,0) } ?? 0 }
    var monitorHealthy:Bool {
        guard let monitorRoute else { return false }
        return !routeChanged && ASFormatErrors(monitorRoute)==0
    }
    func setMonitorGain(_ db:Double) {
        if let monitorRoute { ASMonitorGain(monitorRoute,Float(pow(10,min(12,max(-30,db))/20))) }
    }
    var snapshot: SignalSnapshot {
        var v=SignalSnapshot(captured:captured,frames:frames,raw:tap?.peaks ?? [],
                             sources:appPlan.stems.map(\.id),mix:level,errors:tap?.formatErrors ?? 0,resets:resets)
        v.contributions=tap?.contributions(speakers) ?? [:]
        if let bus {
            for (i,d) in speakers.enumerated() {
                if ASDucking(bus,UInt32(i)) { v.ducking.insert(d.uid) }
                v.rendered[d.uid]=ASOutputPeak(bus,UInt32(i))
                if ASEffectsActive(bus,UInt32(i)) { v.effects.insert(d.uid) }
            }
        }
        return v
    }
    private(set) var speakers: [Endpoint]
    private var tap: Tap?
    private var group: PrivateDevice?
    private var warming: Tap?
    var appPlan: AppPlan { tap?.plan ?? AppPlan() }
    func hold() { if let bus { ASHold(bus) } }
    func updateApps(_ mix: InputMix, plan:AppPlan) {
        tap?.reuseLayout(plan)
        warming?.reuseLayout(plan)
        tap?.update(mix,devices:speakers)
        warming?.update(mix,devices:speakers)
    }
    func cancelWarmup() { warming?.stop(); warming=nil }
    @MainActor func install(_ candidate: Tap, mix: InputMix) async throws {
        guard let bus, candidate.rate == rate else { throw AudioFailure("Capture format changed.") }
        warming = candidate
        defer {
            if warming === candidate { candidate.stop(); warming=nil }
        }
        try candidate.start(bus,mix:mix,devices:speakers,waiting:true)
        for _ in 0..<60 {
            try Task.checkCancellation()
            guard warming === candidate else { throw CancellationError() }
            if candidate.ready {
                tap?.stop()
                candidate.activate()
                tap=candidate
                warming=nil
                return
            }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        throw AudioFailure("No audio callback for this app mix.")
    }
    private var phonePulls=[(PhonePeer,UUID)]()
    private var outputs = [OpaquePointer]()
    private var watches = [JackWatch]()
    var routeChanged: Bool { outputs.contains { ASInvalidated($0) } }
    private var bus: OpaquePointer?
    private(set) var independent = false
    var rate: Double { tap?.rate ?? speakers.first?.rate ?? 0 }
    var level: Float { bus.map { ASLevel($0) } ?? 0 }
    var captured: UInt64 { bus.map { ASCaptured($0) } ?? 0 }
    var frames: [UInt64] { outputs.map { ASFrames($0) } }
    var resets: UInt32 { outputs.reduce(0) { $0 &+ ASResets($1) } }
    var mode: String { independent ? "Independent" : "Shared clock" }
    var sending: Set<String> {
        guard let bus else { return [] }
        let cutoff = ASClock()-1.8
        return Set(speakers.indices.compactMap { ASLastSignal(bus,UInt32($0)) > cutoff ? speakers[$0].uid : nil })
    }

    init(_ devices: [Endpoint], systemAudio: Bool = true, separate: Bool = false, plan: AppPlan = AppPlan(), mix: InputMix? = nil, monitor: Endpoint? = nil) throws {
        speakers = devices
        if let input=monitor {
            guard !systemAudio, input.canMonitor(to:devices),
                  let now=HAL.device(input.object), now.hardwareUID==input.hardwareUID,
                  now.monitorInput, now.inputs==input.inputs, now.members==input.members, now.rate==input.rate
            else { throw AudioFailure("Input or output changed. Select compatible devices.") }
            try HAL.checkPCM(input.object,HAL.input,rate:input.rate,channels:input.inputs)
        } else if systemAudio { tap = try Tap(plan) }
        guard let mixer = ASCreate(monitor?.rate ?? rate, UInt32(max(1,speakers.count))) else { throw AudioFailure("Unsupported audio rate.") }
        bus = mixer
        do {
            if let input=monitor {
                let block=([input]+devices).map {
                    $0.phone != nil ? 0.010 : Double(HAL.value($0.object,kAudioDevicePropertyBufferFrameSize,UInt32(512)))/$0.rate
                }.max() ?? 0
                guard let route=ASMonitorInput(mixer,UInt32(input.inputs),max(0.032,block*3)) else {
                    throw AudioFailure("Unsupported input format.")
                }
                monitorRoute=route
            }
            if devices.isEmpty && systemAudio {
                ASHold(mixer)
            } else {
                try connect(devices, separate: separate)
            }
            let initial=mix ?? InputMix(defaults:Set(devices.map(\.uid)),levels:[:])
            try tap?.start(mixer,mix:initial,devices:devices,waiting:false)
            if let input=monitor, let route=monitorRoute {
                try requireAudio(ASStart(route,input.object),"Open "+input.name+" for Input Monitor")
            }
        } catch {
            close()
            throw error
        }
    }

    func connect(_ devices: [Endpoint], separate: Bool) throws {
        guard !Endpoint.overlaps(devices) else { throw AudioFailure("Select either an audio group or its individual devices, not both.") }
        guard !devices.isEmpty, devices.allSatisfy({ device in
            if device.phone != nil { return device.speaker && device.outputs==2 && device.rate==48000 }
            guard device.speaker, let now = HAL.device(device.object) else { return false }
            return now.uid == device.uid && now.kind == device.kind && now.outputs == device.outputs && now.members == device.members
        }) else {
            throw AudioFailure("Audio output changed. Check the connection and retry.")
        }
        if !outputs.isEmpty || speakers.isEmpty {
            // Keep the muted system tap alive across route changes so the original never leaks through.
            closeOutputs()
            ASResize(bus,UInt32(devices.count))
            tap?.invalidateLayout()
        }
        speakers=devices
        independent=false
        if !separate && devices.count > 1 && !devices.contains(where: { $0.independentOnly }) {
            do {
                let agg = try PrivateDevice.outputs(devices)
                group = agg
                try play(agg.id, first: 0, devices: devices)
            } catch { closeOutputs() }
        }
        if outputs.isEmpty {
            independent = true
            for (i,d) in devices.enumerated() {
                try play(d.object, first: i, devices: [d])
            }
        }
    }

    private func play(_ id: AudioObjectID, first: Int, devices: [Endpoint]) throws {
        let widths = devices.map { UInt32($0.outputs) }
        let sr = devices[0].rate
        if let phone=devices.first?.phone {
            guard devices.count==1,let route=ASOutput(bus,sr,UInt32(first),1,widths) else {
                throw AudioFailure("Unsupported Android output.")
            }
            outputs.append(route)
            let token=phone.attach { samples in
                samples.withUnsafeMutableBufferPointer { ASRenderPhone(route,$0.baseAddress,UInt32($0.count/2)) }
            }
            phonePulls.append((phone,token))
            return
        }
        try HAL.checkPCM(id, HAL.output, rate: sr, channels: Int(widths.reduce(0,+)))
        guard let out = ASOutput(bus, sr, UInt32(first), UInt32(widths.count), widths) else {
            throw AudioFailure("Unsupported channel layout.")
        }
        outputs.append(out)
        for (index,device) in devices.enumerated() {
            let pair = device.pair
            guard ASSetPair(out,UInt32(index),pair[0],pair[1]) else { throw AudioFailure("Invalid stereo pair.") }
            if device.kind == .wired || device.kind == .builtIn { watches.append(try JackWatch(device,route:out)) }
        }
        try requireAudio(ASStart(out, id), "Open \(devices[0].name) for playback")
    }

    func set(_ index: Int, gain: Double, delay: Double) {
        if let bus { ASSet(bus, UInt32(index), Float(gain), delay) }
    }
    func setEffects(_ index: Int, enabled: Bool, boost: Float, bass: Float, bands: [Float], balance: Float, night: Bool, intensity: Float) {
        guard let bus, speakers.indices.contains(index), bands.count == 10 else { return }
        ASSetTone(bus,UInt32(index),speakers[index].rate,enabled,boost,bass,bands,balance,night,speakers[index].supportsHeadphones ? intensity : 0)
    }
    func ping(_ index: Int, when: Double = ASClock()+0.20, count: Int = 1, delayed: Bool = false) {
        if let bus { ASPing(bus, Int32(index), when, Int32(count), delayed) }
    }
    func calibration(_ enabled: Bool) {
        if let bus { ASCalibrating(bus, enabled) }
    }
    private func closeOutputs() {
        for route in outputs { ASInvalidate(route) }
        for (phone,token) in phonePulls { phone.detach(token) }
        phonePulls.removeAll()
        for watch in watches { watch.stop() }
        watches.removeAll()
        for route in outputs { ASClose(route) }
        outputs.removeAll()
        group = nil
    }
    func park() {
        hold()
        closeOutputs()
        speakers = []
    }
    func close() {
        if let route=monitorRoute {
            for output in outputs { ASInvalidate(output) }
            ASClose(route)
            monitorRoute=nil
        }
        warming?.stop()
        warming=nil
        tap?.stop()
        closeOutputs()
        tap = nil
        if let bus { ASDestroy(bus) }
        bus = nil
    }
    deinit { close() }
}
