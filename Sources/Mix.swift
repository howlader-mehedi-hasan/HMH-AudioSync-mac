import Foundation

struct Room: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    var alias: String
    var selected = false
    var volume = 1.0
    var muted = false
    var manual: Double?
    var measured: Double?
    var measuredAt: Date?
    var title: String { alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : alias }
}

struct Mix: Codable, Equatable {
    var master = 0.45
    var muted = false
    var rooms: [Room] = []
    var micUID: String?

    mutating func discover(_ devices: [Endpoint]) {
        for d in devices where d.speaker && !rooms.contains(where: { $0.id == d.uid }) {
            let n = rooms.filter { $0.name == d.name }.count + 1
            let duplicate = devices.filter { $0.speaker && $0.name == d.name }.count > 1 || n > 1
            rooms.append(Room(id:d.uid, name:d.name, alias:duplicate ? "\(d.name) · \(n)" : d.name))
        }
    }
    func active(_ devices: [Endpoint]) -> [Endpoint] {
        rooms.filter(\.selected).compactMap { room in devices.first { $0.speaker && $0.uid == room.id } }
    }
    func gain(_ room: Room) -> Double {
        muted || room.muted ? 0 : min(1,max(0,master))*min(1,max(0,room.volume))
    }
    func hasCalibration(_ devices: [Endpoint]) -> Bool {
        let dates = devices.compactMap { d in rooms.first { $0.id == d.uid }?.measuredAt }
        return dates.count == devices.count && Set(dates).count == 1
    }
    func delays(_ devices: [Endpoint]) -> [String:Double] {
        let activeRooms = devices.compactMap { d in rooms.first { $0.id == d.uid } }
        let measured = activeRooms.compactMap(\.measured)
        // Never compare a microphone round trip with a HAL output-only estimate.
        let values = hasCalibration(devices) && measured.count == devices.count ? measured : devices.map(\.latency)
        let maxMS = values.max() ?? 0
        var output = [String:Double]()
        for (r, latency) in zip(activeRooms, values) {
            output[r.id] = min(1000,max(0,r.manual ?? (maxMS-latency)))
        }
        return output
    }
    mutating func apply(_ readings: [String: Double]) throws {
        guard let high = readings.values.max(), let low = readings.values.min(),
              high-low <= 1000, low >= 0, high <= 1500 else {
            throw AudioFailure("The delay difference exceeds 1,000 ms. Check Bluetooth and retry.")
        }
        let date = Date()
        for i in rooms.indices {
            if let ms = readings[rooms[i].id] {
                rooms[i].measured = ms
                rooms[i].manual = nil
                rooms[i].measuredAt = date
            }
        }
    }
}
