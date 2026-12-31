import AppKit
import CoreAudio

enum DuckRole: String, Codable, CaseIterable {
    case priority = "Priority"
    case music = "Lower music"
    var routeCode: UInt8 { self == .priority ? 2 : 3 }
}

struct AppLevel: Codable, Equatable {
    var volume = 1.0
    var muted = false
    // nil follows the default group. An empty explicit set deliberately sends nowhere.
    var outputs: Set<String>?
    var name: String?
    var duck: DuckRole?
    mutating func select(_ uid: String) {
        var set=outputs ?? []
        if !set.insert(uid).inserted { set.remove(uid) }
        outputs=set
    }
    var gain: Float { muted ? 0 : Float(min(1,max(0,volume))) }
}

struct AudioApp: Identifiable, Equatable {
    let id: String
    let name: String
    let processes: [AudioObjectID]
    struct Client {
        let object: AudioObjectID
        let bundle: String
        let name: String
        let playing: Bool
    }

    static func grouped(_ clients: [Client], excluding own: AudioObjectID, keeping saved: Set<String> = []) -> [AudioApp] {
        let groups = Dictionary(grouping: clients.filter { $0.object != own && $0.object != 0 }) { client in
            let key = client.bundle.lowercased()
            return key.components(separatedBy: ".helper").first ?? key
        }
        return groups.compactMap { key, members -> AudioApp? in
            guard !key.isEmpty, saved.contains(key) || members.contains(where: \.playing) else { return nil }
            let name = members.first { $0.bundle.lowercased() == key }?.name ?? members[0].name
            return AudioApp(id:key, name:name.components(separatedBy:" Helper")[0],
                            processes:Array(Set(members.map(\.object))).sorted())
        }.sorted { $0.id < $1.id }
    }

    static func live(keeping saved: Set<String> = []) -> [AudioApp] {
        guard let own = try? HAL.ourProcess() else { return [] }
        let clients = HAL.ids(HAL.system,kAudioHardwarePropertyProcessObjectList).compactMap { object -> Client? in
            let pid = HAL.value(object,kAudioProcessPropertyPID,pid_t(0))
            guard pid > 0, pid != getpid(), object != own else { return nil }
            let running = NSRunningApplication(processIdentifier:pid)
            // A nested Helper.app normally lives inside the owning application's bundle.
            let path = running?.bundleURL?.path ?? ""
            var owner: Bundle?
            if let end = path.range(of:".app/")?.lowerBound { owner = Bundle(path:String(path[..<end])+".app") }
            let bundle = owner?.bundleIdentifier ?? running?.bundleIdentifier ?? HAL.string(object,kAudioProcessPropertyBundleID) ?? ""
            let label = owner?.object(forInfoDictionaryKey:"CFBundleName") as? String ?? running?.localizedName ?? bundle
            guard !bundle.isEmpty, bundle != Bundle.main.bundleIdentifier else { return nil }
            return Client(object:object,bundle:bundle,name:label,
                          playing:HAL.value(object,kAudioProcessPropertyIsRunningOutput,UInt32(0)) != 0)
        }
        return grouped(clients,excluding:own,keeping:saved)
    }
}

struct InputMix: Equatable {
    let defaults: Set<String>
    let levels: [String:AppLevel]
    var guarded: Bool { levels.values.contains { $0.outputs != nil } }
}

struct AppPlan: Equatable {
    let guarded: Bool
    struct Stem: Equatable {
        let id: String
        let processes: [AudioObjectID]
    }
    var stems: [Stem] = []
    init(_ apps: [AudioApp] = [], levels: [String:AppLevel] = [:], meterAll: Bool = false) {
        guarded = levels.values.contains { $0.outputs != nil }
        var assigned = Set<AudioObjectID>()
        for app in apps where meterAll || guarded || (levels[app.id]?.gain ?? 1) != 1 {
            let processes = app.processes.filter { assigned.insert($0).inserted }
            if !processes.isEmpty { stems.append(Stem(id:app.id,processes:processes)) }
        }
    }
    // Row per physical endpoint, column zero is the residual global stream.
    // A guarded mix never forwards residual audio, even before a new process is identified.
    func matrix(_ mix: InputMix, devices: [Endpoint]) -> [UInt8] {
        var table=[UInt8]()
        for d in devices {
            table.append(!guarded && !mix.guarded && mix.defaults.contains(d.uid) ? 1 : 0)
            for stem in stems {
                let outputs=mix.levels[stem.id]?.outputs ?? mix.defaults
                table.append(outputs.contains(d.uid) ? (mix.levels[stem.id]?.duck?.routeCode ?? 1) : 0)
            }
        }
        return table
    }
    func exclusions(_ own: AudioObjectID) -> [AudioObjectID] { [own]+stems.flatMap(\.processes) }
}

// One private aggregate clocks all stems. Pair zero contains every other process.
final class Tap {
    private var ids = [AudioObjectID]()
    private var source: PrivateDevice?
    private var input: OpaquePointer?
    private var installed: [UInt8]?
    func invalidateLayout() { installed=nil }
    private(set) var plan: AppPlan
    func reuseLayout(_ next: AppPlan) {
        // A mode change alone only changes the matrix, never the process list.
        if next.stems == plan.stems { plan=next }
    }
    private(set) var rate = 0.0
    var formatErrors: UInt32 { input.map { ASFormatErrors($0) } ?? 0 }
    var peaks: [Float] {
        guard let input else { return [] }
        return (0...plan.stems.count).map { ASRawPeak(input,UInt32($0)) }
    }
    func contributions(_ devices: [Endpoint]) -> [String:Set<String>] {
        guard let input else { return [:] }
        var result=[String:Set<String>]()
        for (j,d) in devices.enumerated() {
            for (k,stem) in plan.stems.enumerated() where ASContribution(input,UInt32(j),UInt32(k)) > 0.00001 {
                result[stem.id,default:[]].insert(d.uid)
            }
        }
        return result
    }
    var ready: Bool { input.map { ASFrames($0) > 0 } ?? false }

    init(_ plan: AppPlan = AppPlan()) throws {
        self.plan = plan
        let own = try HAL.ourProcess()
        var uids = [String]()
        for index in 0...plan.stems.count {
            let description = index == 0
                ? CATapDescription(stereoGlobalTapButExcludeProcesses:plan.exclusions(own))
                : CATapDescription(stereoMixdownOfProcesses:plan.stems[index-1].processes)
            description.name = "HMH AudioSync • \(index)"
            description.uuid = UUID()
            description.isPrivate = true
            description.muteBehavior = .mutedWhenTapped
            if #available(macOS 26, *) { description.isProcessRestoreEnabled = false }
            var id: AudioObjectID = 0
            try requireAudio(AudioHardwareCreateProcessTap(description,&id),"Allow System Audio Recording in Privacy & Security")
            ids.append(id)
            uids.append(HAL.string(id,kAudioTapPropertyUID) ?? description.uuid.uuidString)
        }
        let subs: [[String:Any]] = uids.map { [kAudioSubTapUIDKey:$0,kAudioSubTapDriftCompensationKey:true] }
        let agg = try PrivateDevice([kAudioAggregateDeviceTapListKey:subs,kAudioAggregateDeviceTapAutoStartKey:false])
        source = agg
        var ordered = uids.count == 1
        for _ in 0..<40 {
            rate = HAL.value(agg.id,kAudioDevicePropertyNominalSampleRate,0.0)
            if rate > 0 && HAL.channels(agg.id,HAL.input) == 2*uids.count {
                if uids.count > 1 {
                    let order: Unmanaged<CFArray>? = HAL.value(agg.id,kAudioAggregateDevicePropertyTapList,Optional<Unmanaged<CFArray>>.none)
                    let keys=order?.takeRetainedValue() as? [String] ?? []
                    ordered=keys.map({ $0.lowercased() }) == uids.map({ $0.lowercased() })
                        && HAL.ids(agg.id,kAudioAggregateDevicePropertySubTapList).count == uids.count
                }
                if ordered { break }
            }
            Thread.sleep(forTimeInterval:0.02)
        }
        try HAL.checkPCM(agg.id,HAL.input,rate:rate,channels:2*uids.count)
        guard ordered else { throw AudioFailure("App channel order could not be verified. Retry Re-Sync.") }
    }
    func start(_ bus: OpaquePointer, mix: InputMix, devices: [Endpoint], waiting: Bool) throws {
        guard let source, let route = ASInput(bus) else { throw AudioFailure("Cannot open capture.") }
        input = route
        ASPrepareInput(route,UInt32(plan.stems.count),waiting)
        update(mix,devices:devices)
        try requireAudio(ASStart(route,source.id),"Start system audio. Check System Audio Recording permission")
    }
    func update(_ mix: InputMix, devices: [Endpoint]) {
        guard let input else { return }
        for (i,stem) in plan.stems.enumerated() { ASAppGain(input,UInt32(i),mix.levels[stem.id]?.gain ?? 1) }
        let table=plan.matrix(mix,devices:devices)
        // App slider changes touch only atomic gains. Routing edits publish a new matrix.
        if installed != table {
            ASRouting(input,UInt32(devices.count),table)
            installed=table
        }
    }
    func activate() { if let input { ASActivateInput(input) } }
    func stop() { if let input { ASClose(input) }; input=nil }
    deinit {
        stop()
        source=nil
        for id in ids { AudioHardwareDestroyProcessTap(id) }
    }
}
