import CoreAudio
import Foundation

final class DefaultOutputWatch {
    private let listener:AudioObjectPropertyListenerBlock
    private var address=HAL.address(kAudioHardwarePropertyDefaultOutputDevice)
    init(_ changed:@escaping ()->Void) {
        listener={ _,_ in changed() }
        AudioObjectAddPropertyListenerBlock(HAL.system,&address,.main,listener)
    }
    deinit { AudioObjectRemovePropertyListenerBlock(HAL.system,&address,.main,listener) }
}

struct MasterLevel: Equatable {
    var volume: Float
    var muted: Bool
}

protocol MasterPort: AnyObject {
    var id: AudioObjectID { get }
    func read() -> MasterLevel?
    func write(volume:Float?, muted:Bool?) -> Bool
    func close()
}

// Only attach to the output-only HMH driver. Never proxy a physical device,
// the legacy aggregate, or the last selected device after a default change.
final class MacVolume: MasterPort {
    let id: AudioObjectID
    private struct Property {
        let object: AudioObjectID
        let address: AudioObjectPropertyAddress
        func get<T>(_ fallback:T) -> T? {
            var value=fallback, a=address, bytes=UInt32(MemoryLayout<T>.size)
            let result=withUnsafeMutablePointer(to:&value) {
                AudioObjectGetPropertyData(object,&a,0,nil,&bytes,$0)
            }
            guard result==noErr, bytes==MemoryLayout<T>.size else { return nil }
            return value
        }
        func set<T>(_ value:T) -> Bool {
            var a=address
            return withUnsafePointer(to:value) {
                AudioObjectSetPropertyData(object,&a,0,nil,UInt32(MemoryLayout<T>.size),$0)==noErr
            }
        }
        var writable: Bool {
            var a=address, result:DarwinBoolean=false
            return AudioObjectIsPropertySettable(object,&a,&result)==noErr && result.boolValue
        }
    }
    private let level, mute: Property
    private let listener: AudioObjectPropertyListenerBlock
    private var watched=[Property]()
    static var current:AudioObjectID {
        HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0))
    }
    static func matches(_ id:AudioObjectID) -> Bool {
        id != 0 && id==current && HAL.string(id,kAudioDevicePropertyDeviceUID)==SystemOutput.nativeUID
    }
    init?(_ device:AudioObjectID, changed:@escaping ()->Void) {
        guard Self.matches(device) else { return nil }
        let controls=HAL.ids(device,kAudioObjectPropertyControlList)
        func control(_ type:UInt32, _ selector:UInt32, _ alias:UInt32) -> Property? {
            let deviceValue=Property(object:device,address:HAL.address(alias,HAL.output))
            if deviceValue.writable { return deviceValue }
            for obj in controls where HAL.value(obj,kAudioObjectPropertyClass,UInt32(0))==type &&
                    HAL.value(obj,kAudioControlPropertyScope,UInt32(0))==HAL.output &&
                    HAL.value(obj,kAudioControlPropertyElement,UInt32.max)==0 {
                let p=Property(object:obj,address:HAL.address(selector))
                if p.writable { return p }
            }
            return nil
        }
        guard let v=control(kAudioVolumeControlClassID,kAudioLevelControlPropertyScalarValue,kAudioDevicePropertyVolumeScalar),
              let m=control(kAudioMuteControlClassID,kAudioBooleanControlPropertyValue,kAudioDevicePropertyMute) else { return nil }
        id=device; level=v; mute=m
        listener={ _,_ in changed() }
        for p in [v,m] {
            var a=p.address
            if AudioObjectAddPropertyListenerBlock(p.object,&a,.main,listener)==noErr { watched.append(p) }
        }
    }
    func read() -> MasterLevel? {
        guard Self.matches(id),let v=level.get(Float(0)),v.isFinite,(0...1).contains(v),
              let m=mute.get(UInt32(0)) else { return nil }
        return MasterLevel(volume:v,muted:m != 0)
    }
    func write(volume:Float?,muted:Bool?) -> Bool {
        guard Self.matches(id) else { return false }
        if let volume, (!volume.isFinite || !level.set(min(1,max(0,volume)))) { return false }
        if let muted, (!Self.matches(id) || !mute.set(UInt32(muted ? 1:0))) { return false }
        return true
    }
    func close() {
        for p in watched {
            var a=p.address
            AudioObjectRemovePropertyListenerBlock(p.object,&a,.main,listener)
        }
        watched.removeAll()
    }
    deinit { close() }
}
