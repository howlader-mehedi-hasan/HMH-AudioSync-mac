import Foundation

struct Room: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var alias: String
    var selected = false
    var volume = 1.0
    var muted = false
    var manual: Double?
    var measured: Double?
    var measuredAt: Date?
    var kind: OutputKind?
    var tone: Tone?
    func matches(_ device: Endpoint) -> Bool {
        device.uid == id && device.kind == (kind ?? .bluetooth)
    }
    var title: String { alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : alias }
}

enum Profile: String, CaseIterable {
    case music = "Music", movie = "Movie", voice = "Voice", night = "Night"
    var bands: [Double] {
        switch self {
        case .music: return [2,2,1,0,-1,0,1,1,2,1]
        case .movie: return [3,3,1,-1,0,1,2,2,1,0]
        case .voice: return [-8,-6,-4,-2,0,2,4,3,0,-2]
        case .night: return [-9,-7,-5,-2,0,1,2,0,-3,-5]
        }
    }
    var bass: Double { self == .movie ? 3 : self == .music ? 1.5 : 0 }
}

struct Tone: Codable, Equatable {
    var balance = 0.0
    var spatial: Double?
    var profile: Profile? {
        Profile.allCases.first { $0.bands == bands && $0.bass == bass && boost == 0 }
    }
    mutating func apply(_ preset: Profile) {
        enabled=true
        bands=preset.bands
        bass=preset.bass
        boost=0
    }
    func edited(from previous: Tone) -> Tone {
        var result=self
        if !enabled && (boost != previous.boost || bass != previous.bass || bands != previous.bands ||
                        balance != previous.balance) { result.enabled=true }
        return result
    }
    var enabled = false
    var boost = 0.0
    var bass = 0.0
    var bands = [Double](repeating:0,count:10)
}

struct Mix: Codable, Equatable {
    var master = 0.45
    var muted = false
    var rooms: [Room] = []
    var micUID: String?
    var tone: Tone?
    var bypassAll: Bool?
    func effectiveTone(_ room: Room) -> Tone {
        var result=room.tone ?? tone ?? Tone()
        // Headphone processing is local to a deliberately selected output.
        result.spatial=room.tone?.spatial
        if bypassAll == true { result.enabled=false }
        return result
    }
    var apps: [String:AppLevel]?
    var allAppsTogether: Bool?
    var routingRevision: Int?
    // A lock is independent of previously saved routes, All apps and scene recall.
    var privateOutputs: [String:String]?
    var locks: [String:String] { privateOutputs ?? [:] }
    // 2.4 could show four selected speakers while an earlier destination list
    // silently restricted a player to two. Resolve this once in standby.
    mutating func prepareForLaunch(_ devices:[Endpoint]) {
        guard routingRevision == nil else { return }
        routingRevision=1
        let checked=Set(devices.filter { $0.speaker && defaultIDs.contains($0.uid) }.map(\.uid))
        let saved=levels.values.compactMap(\.outputs)
        // Do not revive deliberately silent routes, disconnected destinations,
        // or routes to devices outside the checked group.
        if hasRoutes && saved.allSatisfy({ !$0.isEmpty && $0.isSubset(of:checked) }) &&
            saved.contains(where:{ $0.isStrictSubset(of:checked) }) {
            allAppsTogether=true
        }
    }
    var levels: [String:AppLevel] { apps ?? [:] }
    mutating func setApp(_ key: String, _ level: AppLevel) {
        var values = levels
        values[key] = level.outputs == nil && level.volume == 1 && !level.muted && level.duck == nil && locks[key] == nil ? nil : level
        apps = values
    }

    var explicitIDs: Set<String> { levels.values.reduce(into:Set(locks.values)) { $0.formUnion($1.outputs ?? []) } }
    var defaultIDs: Set<String> { Set(rooms.filter(\.selected).map(\.id)) }
    var inputMix: InputMix {
        var actual=allAppsTogether == true ? levels.mapValues { saved in
            var value=saved
            value.outputs=nil
            return value
        } : levels
        for (key,id) in locks { actual[key,default:AppLevel()].outputs=[id] }
        return InputMix(defaults:defaultIDs,levels:actual)
    }
    var hasSavedRoutes: Bool { levels.values.contains { $0.outputs != nil } }
    var hasRoutes: Bool { !locks.isEmpty || (allAppsTogether != true && hasSavedRoutes) }
    // Sort only the presentation. The engine keeps its stable room and channel order.
    func roomIDs(_ devices:[Endpoint], online:Bool) -> [String] {
        rooms.filter { room in devices.contains(where:room.matches) == online }
            .sorted {
                let a = $0.kind == .aggregate || $0.kind == .virtual
                let b = $1.kind == .aggregate || $1.kind == .virtual
                if a != b { return !a }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }.map(\.id)
    }
    mutating func choose(_ id:String, selected:Bool, devices:[Endpoint]) {
        guard let index=rooms.firstIndex(where:{$0.id==id}) else { return }
        if selected, let target=devices.first(where:rooms[index].matches) {
            for other in devices where other.uid != id && Endpoint.overlaps([target,other]) {
                if let i=rooms.firstIndex(where:{ $0.matches(other) }) { rooms[i].selected=false }
            }
        }
        rooms[index].selected=selected
    }
    func appRows(_ live: [AudioApp]) -> [AudioApp] {
        live + levels.keys.sorted().compactMap { key in
            guard !live.contains(where:{ $0.id == key }) else { return nil }
            return AudioApp(id:key,name:levels[key]?.name ?? key,processes:[])
        }
    }
    mutating func discover(_ devices: [Endpoint]) {
        for d in devices where d.speaker {
            if let index = rooms.firstIndex(where: { $0.id == d.uid }) {
                // Legacy rooms were Bluetooth-only. Don't transfer their selection across transports.
                if rooms[index].kind == nil && d.kind == .bluetooth { rooms[index].kind = .bluetooth }
                if rooms[index].matches(d), rooms[index].name != d.name {
                    let prefix=rooms[index].name+" · "
                    if rooms[index].alias.hasPrefix(prefix), Int(rooms[index].alias.dropFirst(prefix.count)) != nil {
                        rooms[index].alias=""
                    }
                    rooms[index].name=d.name
                }
                continue
            }
            let n = rooms.filter { $0.name == d.name }.count + 1
            let duplicate = devices.filter { $0.speaker && $0.name == d.name }.count > 1 || n > 1
            rooms.append(Room(id:d.uid, name:d.name, alias:duplicate ? "\(d.name) · \(n)" : d.name, kind:d.kind))
        }
    }
    func active(_ devices: [Endpoint]) -> [Endpoint] {
        let used=inputMix.levels.values.reduce(into:defaultIDs) { $0.formUnion($1.outputs ?? []) }
        return rooms.filter { used.contains($0.id) }.compactMap { room in devices.first { room.matches($0) } }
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

enum SoloTarget: Equatable {
    case app(String), output(String)
}

extension Mix {
    // Solo is a listening overlay. Never rewrite a saved volume, mute or route.
    func monitored(_ solo: SoloTarget?) -> InputMix {
        let base=inputMix
        guard case .app(let id)? = solo else { return base }
        var isolated=base.levels.mapValues { level -> AppLevel in
            var copy=level
            copy.outputs=[]
            return copy
        }
        var only=base.levels[id] ?? AppLevel()
        only.outputs=only.outputs ?? base.defaults
        isolated[id]=only
        return InputMix(defaults:[],levels:isolated)
    }

    mutating func toggleRoute(_ client: AudioApp, device: String) {
        guard locks[client.id] == nil else { return }
        var level=levels[client.id] ?? AppLevel()
        level.name=client.name
        if level.outputs == nil { level.outputs=defaultIDs }
        level.select(device)
        setApp(client.id,level)
        allAppsTogether=false
    }
}

struct MixerScene: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var snapshot: Mix

    init(name: String, mix: Mix, id: UUID = UUID()) {
        self.id=id
        self.name=name
        snapshot=mix
    }

    func restored(over current: Mix) -> Mix {
        var next=current
        next.allAppsTogether=snapshot.allAppsTogether
        next.tone=snapshot.tone
        next.bypassAll=snapshot.bypassAll
        next.apps=snapshot.apps
        // Do not revive a forgotten lock or undo a newer privacy choice.
        for key in current.locks.keys {
            next.setApp(key,current.levels[key] ?? AppLevel())
        }
        for i in next.rooms.indices {
            let room=next.rooms[i]
            guard let saved=snapshot.rooms.first(where:{ $0.id==room.id && $0.kind==room.kind }) else {
                next.rooms[i].selected=false
                continue
            }
            next.rooms[i].selected=saved.selected
            next.rooms[i].volume=saved.volume
            next.rooms[i].muted=saved.muted
            next.rooms[i].manual=saved.manual
            next.rooms[i].tone=saved.tone
        }
        for var saved in snapshot.rooms where !next.rooms.contains(where:{ $0.id==saved.id }) {
            saved.measured=nil
            saved.measuredAt=nil
            next.rooms.append(saved)
        }
        return next
    }
}

struct SyncMeasurement: Codable, Equatable {
    var date: Date
    var mic: String
    var values: [String:Double]
    var verifiedGap: Double?
    func changed(_ devices:[Endpoint]) -> Bool { Set(values.keys) != Set(devices.map(\.uid)) }
}

enum MixerShortcut: Codable, Equatable {
    case mute(String), scene(UUID)
}

struct MixerLibrary: Codable, Equatable {
    var scenes: [MixerScene]=[]
    var favorites: [String:String]=[:]
    var shortcuts: [Int:MixerShortcut]=[:]
    var measurements: [SyncMeasurement]=[]
}
