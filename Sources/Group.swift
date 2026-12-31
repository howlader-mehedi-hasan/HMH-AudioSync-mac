import CoreAudio
import Foundation

final class PrivateDevice {
    private(set) var id: AudioObjectID = 0

    init(_ config: [String: Any]) throws {
        var data = config
        data[kAudioAggregateDeviceNameKey] = "HMH AudioSync"
        data[kAudioAggregateDeviceUIDKey] = "site.howlader.AudioSync." + UUID().uuidString
        data[kAudioAggregateDeviceIsPrivateKey] = true
        try requireAudio(AudioHardwareCreateAggregateDevice(data as CFDictionary, &id), "Create private audio device")
    }

    static func outputs(_ devices: [Endpoint]) throws -> PrivateDevice {
        guard let first = devices.first, devices.allSatisfy({ $0.rate == first.rate && !$0.independentOnly }) else {
            throw AudioFailure("Separate clocks needed for different sample rates.")
        }
        let subs = devices.enumerated().map { index, d -> [String: Any] in
            [kAudioSubDeviceUIDKey: d.uid,
             kAudioSubDeviceDriftCompensationKey: index != 0,
             kAudioSubDeviceDriftCompensationQualityKey: kAudioAggregateDriftCompensationHighQuality]
        }
        let group = try PrivateDevice([
            kAudioAggregateDeviceMainSubDeviceKey: first.uid,
            kAudioAggregateDeviceSubDeviceListKey: subs,
            kAudioAggregateDeviceIsStackedKey: false
        ])
        for _ in 0..<25 {
            let order = HAL.ids(group.id, kAudioAggregateDevicePropertyActiveSubDeviceList)
                .compactMap { HAL.string($0, kAudioDevicePropertyDeviceUID) }
            if order == devices.map(\.uid),
               HAL.channels(group.id, HAL.output) == devices.reduce(0, { $0 + $1.outputs }),
               HAL.value(group.id, kAudioDevicePropertyNominalSampleRate, 0.0) == first.rate {
                return group
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        throw AudioFailure("The aggregate did not expose separate speaker channels in the expected order.")
    }
    deinit { if id != 0 { AudioHardwareDestroyAggregateDevice(id) } }
}
