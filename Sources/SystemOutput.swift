import Foundation
import CoreAudio

// Public, stable, stereo sink only. Playback is still routed exactly once by
// the process taps. Never capture the loopback input or write a default device.
enum SystemOutput {
    static let uid="site.howlader.AudioSync.SystemOutput"
    static let nativeUID="site.howlader.AudioSync.NativeOutput"
    static let name="HMH AudioSync"
    enum State: Equatable {
        case missing, available, conflict, offline, ready, selected
        var label: String {
            switch self {
            case .missing: return "Needs BlackHole 2ch"
            case .available: return "Add Mac output"
            case .conflict: return "Check Audio MIDI Setup"
            case .offline: return "Check BlackHole 2ch"
            case .ready: return "Available in Sound"
            case .selected: return "Selected on Mac"
            }
        }
    }
    static func backing(_ devices:[Endpoint]) -> Endpoint? {
        devices.first {
            $0.transport == kAudioDeviceTransportTypeVirtual && $0.name == "BlackHole 2ch" &&
            $0.outputs == 2 && $0.inputs == 2 && !$0.uid.hasPrefix("site.howlader.AudioSync.")
        }
    }
    static func assess(_ devices:[Endpoint], current:AudioObjectID, members:[String], selectable:Bool) -> State {
        let backing=backing(devices)
        guard let device=devices.first(where:{$0.uid == uid}) else {
            if devices.contains(where:{$0.name == name && $0.transport == kAudioDeviceTransportTypeAggregate && !$0.uid.hasPrefix("site.howlader.AudioSync.")}) { return .conflict }
            return backing == nil ? .missing:.available
        }
        guard device.name == name && device.transport == kAudioDeviceTransportTypeAggregate else { return .conflict }
        guard let backing, !members.isEmpty else { return .offline }
        guard members == [backing.uid] else { return .conflict }
        guard device.outputs == 2 && selectable else { return .offline }
        return current == device.object ? .selected:.ready
    }
    static func inspect(_ devices:[Endpoint]) -> State {
        let d=devices.first { $0.uid == uid }
        let members=d.map { HAL.ids($0.object,kAudioAggregateDevicePropertyActiveSubDeviceList).compactMap { HAL.string($0,kAudioDevicePropertyDeviceUID) } } ?? []
        let selectable=d.map {
            HAL.value($0.object,kAudioDevicePropertyDeviceCanBeDefaultDevice,UInt32(0),HAL.output)==1 &&
            HAL.value($0.object,kAudioDevicePropertyIsHidden,UInt32(0))==0
        } ?? false
        return assess(devices,current:HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0)),members:members,selectable:selectable)
    }
    static func inUse(_ id:AudioObjectID) -> Bool {
        let defaults=[kAudioHardwarePropertyDefaultInputDevice,kAudioHardwarePropertyDefaultOutputDevice,kAudioHardwarePropertyDefaultSystemOutputDevice]
        return defaults.contains { HAL.value(HAL.system,$0,UInt32(0))==id } ||
            HAL.value(id,kAudioDevicePropertyDeviceIsRunningSomewhere,UInt32(1)) != 0
    }
    static func add() throws {
        let all=HAL.devices()
        let state=inspect(all)
        if state == .ready || state == .selected { return }
        guard state == .available, let backing=backing(all) else { throw AudioFailure(state.label) }
        guard !inUse(backing.object) else { throw AudioFailure("BlackHole 2ch is in use. Try again when idle.") }
        let sub:[String:Any]=[kAudioSubDeviceUIDKey:backing.uid,kAudioSubDeviceDriftCompensationKey:false]
        let config:[String:Any]=[kAudioAggregateDeviceNameKey:name,kAudioAggregateDeviceUIDKey:uid,
            kAudioAggregateDeviceIsPrivateKey:false,kAudioAggregateDeviceIsStackedKey:false,
            kAudioAggregateDeviceMainSubDeviceKey:backing.uid,kAudioAggregateDeviceSubDeviceListKey:[sub]]
        var id=AudioObjectID(0)
        try requireAudio(AudioHardwareCreateAggregateDevice(config as CFDictionary,&id),"Add HMH AudioSync in Sound")
        for _ in 0..<60 {
            Thread.sleep(forTimeInterval:0.025)
            let state=inspect(HAL.devices())
            if state == .ready || state == .selected { return }
        }
        if HAL.string(id,kAudioDevicePropertyDeviceUID)==uid && !inUse(id) {
            AudioHardwareDestroyAggregateDevice(id)
        }
        throw AudioFailure("Mac output unavailable. Check Audio MIDI Setup and BlackHole 2ch.")
    }
    static func remove() throws {
        let all=HAL.devices()
        guard inspect(all) == .ready, let d=all.first(where:{$0.uid==uid}), !inUse(d.object) else {
            throw AudioFailure("Choose another Mac output and stop using HMH AudioSync before removing it.")
        }
        try requireAudio(AudioHardwareDestroyAggregateDevice(d.object),"Remove HMH AudioSync from Sound")
    }
}
