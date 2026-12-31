import CoreAudio
import Foundation

struct AudioFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func requireAudio(_ status: OSStatus, _ action: String) throws {
    if status != noErr { throw AudioFailure("\(action) (Core Audio \(status)).") }
}

enum OutputKind: String, Codable {
    case bluetooth = "Bluetooth"
    case hdmi = "HDMI"
    case display = "DisplayPort"
    case usb = "USB"
    case wired = "3.5 mm"
    case builtIn = "Built-in"
    case airPlay = "AirPlay"
    case virtual = "Virtual"
    case aggregate = "Group"
    case phone = "Android"
    case other = "Audio"
}

struct JackState: Equatable {
    var source: UInt32?
    var terminal: UInt32?
    var plugged: Bool?

    // Built-in output UIDs can survive a switch back to internal speakers.
    // Require positive evidence of the current port, never just a name or UID.
    var external: Bool {
        guard plugged != false else { return false }
        let ports = [kAudioStreamTerminalTypeHeadphones, kAudioStreamTerminalTypeLine,
                     0x6864706e, 0x6c6f7574] // 'hdpn', 'lout'
        if let source, !ports.contains(source) { return false }
        if let terminal, terminal != kAudioStreamTerminalTypeUnknown {
            return ports.contains(terminal)
        }
        return source != nil
    }
}

struct Endpoint: Equatable, Identifiable {
    let hardwareUID: String
    let object: AudioObjectID
    let name: String
    let transport: UInt32
    let inputs, outputs: Int
    let rate: Double
    let latency: Double
    var jack = JackState()
    var stereo: [UInt32] = []
    var hidden=false
    var members=[String]()
    var phone:PhonePeer?
    init(uid:String,object:AudioObjectID,name:String,transport:UInt32,inputs:Int,outputs:Int,rate:Double,latency:Double,
         jack:JackState=JackState(),stereo:[UInt32]=[],hidden:Bool=false,members:[String]=[]) {
        hardwareUID=uid; self.object=object; self.name=name; self.transport=transport
        self.inputs=inputs; self.outputs=outputs; self.rate=rate; self.latency=latency
        self.jack=jack; self.stereo=stereo; self.hidden=hidden; self.members=members
    }
    // A single HAL object can alternate between the jack and internal speakers.
    // Existing 3.5 mm routes keep their original UID. Built-in speakers opt in separately.
    var uid:String { kind == .builtIn ? hardwareUID+".hmh-internal" : hardwareUID }
    var id: String { uid }
    var kind: OutputKind? {
        guard outputs > 0, !hidden, !hardwareUID.hasPrefix("site.howlader.AudioSync.") else { return nil }
        if phone != nil { return .phone }
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeHDMI: return .hdmi
        case kAudioDeviceTransportTypeDisplayPort: return .display
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeBuiltIn where jack.external: return .wired
        case kAudioDeviceTransportTypeBuiltIn:
            if jack.source == 0x6973706b || (jack.terminal == kAudioStreamTerminalTypeSpeaker && jack.plugged != true) ||
                (jack.terminal == nil && jack.source == nil && jack.plugged == nil) { return .builtIn }
            return nil
        case kAudioDeviceTransportTypeAirPlay: return .airPlay
        case kAudioDeviceTransportTypeVirtual: return .virtual
        case kAudioDeviceTransportTypeAggregate:
            return members.isEmpty || members.contains(where: { $0.hasPrefix("site.howlader.AudioSync.") }) ? nil : .aggregate
        default: return .other
        }
    }
    var speaker: Bool { kind != nil }
    var independentOnly: Bool { [.builtIn,.wired,.virtual,.aggregate,.airPlay,.phone,.other].contains(kind) }
    var listed: Bool {
        !hidden && outputs>0 && (!hardwareUID.hasPrefix("site.howlader.AudioSync.") ||
            hardwareUID==SystemOutput.uid || hardwareUID==SystemOutput.nativeUID)
    }
    static func overlaps(_ devices:[Endpoint]) -> Bool {
        var seen=Set<String>()
        for d in devices {
            for uid in [d.hardwareUID]+d.members where !seen.insert(uid).inserted { return true }
        }
        return false
    }
    var supportsHeadphones: Bool {
        outputs == 2 && (kind == .wired || kind == .usb || kind == .bluetooth)
    }
    var pair: [UInt32] {
        guard stereo.count == 2, stereo[0] != stereo[1],
              stereo.allSatisfy({ $0 > 0 && $0 <= outputs }) else { return [0, outputs == 1 ? 0 : 1] }
        return stereo.map { $0 - 1 }
    }
    var monitorInput: Bool {
        inputs > 0 && !hidden && !hardwareUID.hasPrefix("site.howlader.AudioSync.") &&
            !members.contains(where:{ $0.hasPrefix("site.howlader.AudioSync.") }) &&
            (8000...192000).contains(rate)
    }
    func canMonitor(to outputs:[Endpoint]) -> Bool {
        guard monitorInput, !outputs.isEmpty, !Endpoint.overlaps(outputs) else { return false }
        let inputIDs=Set([hardwareUID]+members)
        return outputs.allSatisfy { d in
            guard d.speaker else { return false }
            // Duplex hardware can share a UID. Loopback devices and groups must not feed themselves.
            if d.hardwareUID == hardwareUID && transport != kAudioDeviceTransportTypeVirtual &&
                transport != kAudioDeviceTransportTypeAggregate && d.members.isEmpty { return true }
            return inputIDs.isDisjoint(with:[d.hardwareUID]+d.members)
        }
    }
    var mic: Bool {
        inputs > 0 && [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeBuiltIn].contains(transport)
    }
}

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let input = kAudioDevicePropertyScopeInput
    static let output = kAudioDevicePropertyScopeOutput
    static let global = kAudioObjectPropertyScopeGlobal
    static func address(_ key: UInt32, _ scope: UInt32 = global) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func value<T>(_ object: AudioObjectID, _ key: UInt32, _ initial: T, _ scope: UInt32 = global) -> T {
        var prop = address(key, scope), result = initial, size = UInt32(MemoryLayout<T>.size)
        let err = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &prop, 0, nil, &size, $0)
        }
        return err == noErr ? result : initial
    }
    static func string(_ object: AudioObjectID, _ key: UInt32) -> String? {
        let ref: Unmanaged<CFString>? = value(object, key, Optional<Unmanaged<CFString>>.none)
        return ref?.takeRetainedValue() as String?
    }
    static func ids(_ object: AudioObjectID, _ key: UInt32, _ scope: UInt32 = global) -> [AudioObjectID] {
        var prop = address(key, scope), bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &prop, 0, nil, &bytes) == 0, bytes > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(bytes)/4)
        let err = result.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(object, &prop, 0, nil, &bytes, $0.baseAddress!)
        }
        return err == 0 ? Array(result.prefix(Int(bytes)/4)) : []
    }
    static func streams(_ device: AudioObjectID, _ scope: UInt32) -> [AudioStreamBasicDescription] {
        ids(device, kAudioDevicePropertyStreams, scope).map {
            value($0, kAudioStreamPropertyVirtualFormat, AudioStreamBasicDescription())
        }
    }
    static func channels(_ device: AudioObjectID, _ scope: UInt32) -> Int {
        streams(device, scope).reduce(0) { $0 + Int($1.mChannelsPerFrame) }
    }
    static func latency(_ device: AudioObjectID, rate: Double) -> Double {
        let base = Double(value(device, kAudioDevicePropertyLatency, UInt32(0), output))
        let safety = Double(value(device, kAudioDevicePropertySafetyOffset, UInt32(0), output))
        let frames = Double(value(device, kAudioDevicePropertyBufferFrameSize, UInt32(0)))
        let stream = ids(device, kAudioDevicePropertyStreams, output).map {
            value($0, kAudioStreamPropertyLatency, UInt32(0))
        }.max() ?? 0
        return (base + safety + frames + Double(stream)) * 1000 / max(rate, 1)
    }
    static func jackState(_ id: AudioObjectID) -> JackState {
        let stream = ids(id, kAudioDevicePropertyStreams, output).first
        let terminal = stream.map { value($0, kAudioStreamPropertyTerminalType, UInt32(0)) }
        let connected = ids(id, kAudioDevicePropertyJackIsConnected, output).first
        return JackState(source: ids(id,kAudioDevicePropertyDataSource,output).first,
                         terminal: terminal, plugged: connected.map { $0 != 0 })
    }
    static func device(_ id: AudioObjectID) -> Endpoint? {
        guard value(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) != 0,
              let uid = string(id, kAudioDevicePropertyDeviceUID),
              let name = string(id, kAudioObjectPropertyName) else { return nil }
        let rate = value(id, kAudioDevicePropertyNominalSampleRate, 0.0)
        guard rate.isFinite, rate > 0 else { return nil }
        let transport = value(id, kAudioDevicePropertyTransportType, UInt32(0))
        let width = channels(id, output)
        return Endpoint(uid: uid, object: id, name: name, transport: transport,
                        inputs: channels(id, input), outputs: width, rate: rate,
                        latency: latency(id, rate: rate),
                        jack: transport == kAudioDeviceTransportTypeBuiltIn && width > 0 ? jackState(id) : JackState(),
                        stereo: width > 2 ? ids(id,kAudioDevicePropertyPreferredChannelsForStereo,output) : [],
                        hidden: value(id,kAudioDevicePropertyIsHidden,UInt32(0)) != 0,
                        members: transport == kAudioDeviceTransportTypeAggregate ?
                            ids(id,kAudioAggregateDevicePropertyActiveSubDeviceList).compactMap { string($0,kAudioDevicePropertyDeviceUID) } : [])
    }
    static func devices() -> [Endpoint] {
        ids(system, kAudioHardwarePropertyDevices).compactMap(device)
    }
    static func ourProcess() throws -> AudioObjectID {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid(), object = AudioObjectID(0), bytes: UInt32 = 4
        try requireAudio(AudioObjectGetPropertyData(system, &address, 4, &pid, &bytes, &object), "Identify this app")
        guard object != 0 else { throw AudioFailure("Cannot exclude AudioSync from system audio.") }
        return object
    }
}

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
