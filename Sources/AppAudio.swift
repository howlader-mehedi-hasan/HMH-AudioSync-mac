import AppKit
import CoreAudio

struct AppLevel: Codable, Equatable {
    var volume = 1.0
    var muted = false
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

struct AppPlan: Equatable {
    struct Stem: Equatable {
        let id: String
        let processes: [AudioObjectID]
    }
    var stems: [Stem] = []
    init(_ apps: [AudioApp] = [], levels: [String:AppLevel] = [:]) {
        var assigned = Set<AudioObjectID>()
        for app in apps where (levels[app.id]?.gain ?? 1) != 1 {
            let processes = app.processes.filter { assigned.insert($0).inserted }
            if !processes.isEmpty { stems.append(Stem(id:app.id,processes:processes)) }
        }
    }
    func exclusions(_ own: AudioObjectID) -> [AudioObjectID] { [own]+stems.flatMap(\.processes) }
}

// One private aggregate clocks all stems. Pair zero contains every other process.
final class Tap {
    private var ids = [AudioObjectID]()
    private var source: PrivateDevice?
    private var input: OpaquePointer?
    let plan: AppPlan
    private(set) var rate = 0.0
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
        for _ in 0..<40 {
            rate = HAL.value(agg.id,kAudioDevicePropertyNominalSampleRate,0.0)
            if rate > 0 && HAL.channels(agg.id,HAL.input) == 2*uids.count { break }
            Thread.sleep(forTimeInterval:0.02)
        }
        try HAL.checkPCM(agg.id,HAL.input,rate:rate,channels:2*uids.count)
        if uids.count > 1 {
            let order: Unmanaged<CFArray>? = HAL.value(agg.id,kAudioAggregateDevicePropertyTapList,Optional<Unmanaged<CFArray>>.none)
            guard let keys = order?.takeRetainedValue() as? [String],
                  keys.map({ $0.lowercased() }) == uids.map({ $0.lowercased() }) else {
                throw AudioFailure("Unconfirmed app channel order.")
            }
        }
    }
    func start(_ bus: OpaquePointer, levels: [String:AppLevel], waiting: Bool) throws {
        guard let source, let route = ASInput(bus) else { throw AudioFailure("Cannot open capture.") }
        input = route
        ASPrepareInput(route,UInt32(plan.stems.count),waiting)
        update(levels)
        try requireAudio(ASStart(route,source.id),"Start system audio. Check System Audio Recording permission")
    }
    func update(_ levels: [String:AppLevel]) {
        guard let input else { return }
        for (i,stem) in plan.stems.enumerated() { ASAppGain(input,UInt32(i),levels[stem.id]?.gain ?? 1) }
    }
    func activate() { if let input { ASActivateInput(input) } }
    func stop() { if let input { ASClose(input) }; input=nil }
    deinit {
        stop()
        source=nil
        for id in ids { AudioHardwareDestroyProcessTap(id) }
    }
}
