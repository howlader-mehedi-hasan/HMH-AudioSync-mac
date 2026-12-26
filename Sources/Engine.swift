import CoreAudio
import Foundation

extension HAL {
    static func checkPCM(_ id: AudioObjectID, _ scope: UInt32, rate: Double, channels: Int) throws {
        let formats = streams(id, scope)
        guard (8000...192000).contains(rate), channels > 0,
              formats.reduce(0, { $0 + Int($1.mChannelsPerFrame) }) == channels,
              formats.allSatisfy({ $0.mFormatID == kAudioFormatLinearPCM &&
                  $0.mFormatFlags & kAudioFormatFlagIsFloat != 0 && $0.mBitsPerChannel == 32 &&
                  $0.mSampleRate == rate && $0.mBytesPerFrame == 4 * $0.mChannelsPerFrame }) else {
            throw AudioFailure("Audio format changed or is unsupported. Check Audio MIDI Setup and retry.")
        }
    }
}

private final class Tap {
    var id = AudioObjectID(0)
    var source: PrivateDevice?
    var rate = 0.0

    init() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [try HAL.ourProcess()])
        description.name = "HMH AudioSync • System audio"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try requireAudio(AudioHardwareCreateProcessTap(description, &id), "Allow System Audio Recording in Privacy & Security")
        let uid = HAL.string(id, kAudioTapPropertyUID) ?? description.uuid.uuidString
        let sub: [String: Any] = [kAudioSubTapUIDKey: uid, kAudioSubTapDriftCompensationKey: true]
        let agg = try PrivateDevice([kAudioAggregateDeviceTapListKey: [sub],
                                     kAudioAggregateDeviceTapAutoStartKey: false])
        source = agg
        for _ in 0..<40 {
            rate = HAL.value(agg.id, kAudioDevicePropertyNominalSampleRate, 0.0)
            if rate > 0 && HAL.channels(agg.id, HAL.input) == 2 { break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        try HAL.checkPCM(agg.id, HAL.input, rate: rate, channels: 2)
    }
    deinit {
        source = nil
        if id != 0 { AudioHardwareDestroyProcessTap(id) }
    }
}

final class Engine {
    private(set) var speakers: [Endpoint]
    private var tap: Tap?
    private var group: PrivateDevice?
    private var capture: OpaquePointer?
    private var outputs = [OpaquePointer]()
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

    init(_ devices: [Endpoint], systemAudio: Bool = true, separate: Bool = false) throws {
        speakers = devices
        if systemAudio { tap = try Tap() }
        guard let mixer = ASCreate(rate, UInt32(speakers.count)) else { throw AudioFailure("Unsupported audio rate.") }
        bus = mixer
        do {
            try connect(devices, separate: separate)
            if let source = tap?.source, let input = ASInput(mixer) {
                capture = input
                try requireAudio(ASStart(input, source.id), "Start system audio. Check System Audio Recording permission")
            }
        } catch {
            close()
            throw error
        }
    }

    func connect(_ devices: [Endpoint], separate: Bool) throws {
        guard !devices.isEmpty, devices.allSatisfy({ $0.speaker && (1...2).contains($0.outputs) }) else {
            throw AudioFailure("Choose a connected Bluetooth audio output.")
        }
        if !outputs.isEmpty {
            // Keep the muted system tap alive across route changes so the original never leaks through.
            closeOutputs()
            ASResize(bus,UInt32(devices.count))
        }
        speakers=devices
        independent=false
        if !separate && devices.count > 1 {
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
        try HAL.checkPCM(id, HAL.output, rate: sr, channels: Int(widths.reduce(0,+)))
        guard let out = ASOutput(bus, sr, UInt32(first), UInt32(widths.count), widths) else {
            throw AudioFailure("Unsupported channel layout.")
        }
        outputs.append(out)
        try requireAudio(ASStart(out, id), "Open \(devices[0].name) for playback")
    }

    func set(_ index: Int, gain: Double, delay: Double) {
        if let bus { ASSet(bus, UInt32(index), Float(gain), delay) }
    }
    func ping(_ index: Int, when: Double = ASClock()+0.20, count: Int = 1, delayed: Bool = false) {
        if let bus { ASPing(bus, Int32(index), when, Int32(count), delayed) }
    }
    func calibration(_ enabled: Bool) {
        if let bus { ASCalibrating(bus, enabled) }
    }
    private func closeOutputs() {
        for route in outputs { ASClose(route) }
        outputs.removeAll()
        group = nil
    }
    func close() {
        if let capture { ASClose(capture) }
        capture = nil
        closeOutputs()
        tap = nil
        if let bus { ASDestroy(bus) }
        bus = nil
    }
    deinit { close() }
}
