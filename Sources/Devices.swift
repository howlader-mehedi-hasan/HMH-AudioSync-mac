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

struct Endpoint: Equatable, Identifiable {
    let uid: String
    let object: AudioObjectID
    let name: String
    let transport: UInt32
    let inputs, outputs: Int
    let rate: Double
    let latency: Double
    var id: String { uid }
    var bluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    var speaker: Bool { bluetooth && outputs > 0 }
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
    static func devices() -> [Endpoint] {
        ids(system, kAudioHardwarePropertyDevices).compactMap { id in
            guard value(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) != 0,
                  let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            let rate = value(id, kAudioDevicePropertyNominalSampleRate, 0.0)
            guard rate.isFinite, rate > 0 else { return nil }
            return Endpoint(uid: uid, object: id, name: name,
                            transport: value(id, kAudioDevicePropertyTransportType, UInt32(0)),
                            inputs: channels(id, input), outputs: channels(id, output), rate: rate,
                            latency: latency(id, rate: rate))
        }
    }
    static func ourProcess() throws -> AudioObjectID {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid(), object = AudioObjectID(0), bytes: UInt32 = 4
        try requireAudio(AudioObjectGetPropertyData(system, &address, 4, &pid, &bytes, &object), "Identify this app")
        guard object != 0 else { throw AudioFailure("Cannot exclude AudioSync from system audio.") }
        return object
    }
}
