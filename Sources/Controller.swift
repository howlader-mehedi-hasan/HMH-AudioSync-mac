import AppKit
import AVFoundation
import SwiftUI
import ServiceManagement

struct LoginService {
    let status: () -> SMAppService.Status
    let request: (Bool) throws -> Void
    static let mac = LoginService(status:{ SMAppService.mainApp.status },request:{ enable in
        if enable { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    })
}

protocol Playback: AnyObject {
    var snapshot: SignalSnapshot { get }
    var speakers: [Endpoint] { get }
    var rate: Double { get }
    var level: Float { get }
    var captured: UInt64 { get }
    var frames: [UInt64] { get }
    var resets: UInt32 { get }
    var mode: String { get }
    var sending: Set<String> { get }
    var independent: Bool { get }
    var routeChanged: Bool { get }
    func connect(_ devices: [Endpoint], separate: Bool) throws
    func set(_ index: Int, gain: Double, delay: Double)
    func setTone(_ index: Int, tone: Tone)
    func ping(_ index: Int, when: Double, count: Int, delayed: Bool)
    func calibration(_ enabled: Bool)
    func park()
    func close()
}

extension Engine: Playback {
    func setTone(_ index: Int, tone: Tone) {
        setEffects(index, enabled:tone.enabled, boost:Float(tone.boost), bass:Float(tone.bass), bands:tone.bands.map(Float.init), balance:Float(tone.balance), night:tone.profile == .night, intensity:Float(tone.spatial ?? 0))
    }
}

struct MonitorService {
    let authorize: () async -> Bool
    let open: (Endpoint,[Endpoint]) throws -> MonitorPlayback
    static let mac=MonitorService(authorize:{ await AVCaptureDevice.requestAccess(for:.audio) },
        open:{ source,outputs in try Engine(outputs,systemAudio:false,separate:true,monitor:source) })
}

@MainActor final class Controller: ObservableObject {
    private let monitorService: MonitorService?
    private var monitorSession: MonitorPlayback?
    private var monitorTask: Task<Void,Never>?
    private var monitorDevice: Endpoint?
    private var monitorDestinations: [Endpoint]=[]
    private var monitorCounts=[UInt64]()
    private var monitorMisses=0
    var monitorStatusChanged: ((Bool)->Void)?
    @Published private(set) var monitorEnabled=false {
        didSet { if monitorEnabled != oldValue { monitorStatusChanged?(monitorEnabled) } }
    }
    @Published private(set) var monitorReady=false
    @Published private(set) var monitorPeak:Float=0
    @Published private(set) var monitorUID=""
    @Published var monitorMessage:String?
    @Published var monitorDB:Double = -12 {
        didSet { monitorSession?.setMonitorGain(monitorDB) }
    }
    var monitorInputs:[Endpoint] { devices.filter(\.monitorInput) }
    var chosenInput:Endpoint? { monitorInputs.first { $0.hardwareUID==monitorUID } }
    func selectInput(_ id:String) {
        if id != monitorUID { stopMonitor() }
        monitorUID=id
        defaults?.set(id,forKey:"AudioSync.monitorUID")
        monitorMessage=nil
    }
    func stopMonitor(_ message:String?=nil) {
        monitorTask?.cancel()
        monitorTask=nil
        monitorSession?.close()
        monitorSession=nil
        monitorDevice=nil
        monitorDestinations=[]
        monitorCounts=[]
        monitorMisses=0
        monitorPeak=0
        monitorReady=false
        monitorEnabled=false
        monitorMessage=message
    }
    func setMonitor(_ on:Bool) {
        if !on { stopMonitor(); return }
        guard !monitorEnabled, !sleeping, !wizard, !busy, testing==nil, let service=monitorService else { return }
        guard let input=chosenInput else { monitorMessage="প্রথমে Input থেকে ডিভাইস বাছুন।"; return }
        let destinations=checkedOutputs
        guard !destinations.isEmpty else { monitorMessage="Outputs থেকে অন্তত একটি অনলাইন স্পিকার বাছুন।"; return }
        guard input.canMonitor(to:destinations) else {
            monitorMessage="একই ভার্চুয়াল ইনপুট ও আউটপুট বা একই গ্রুপ ব্যবহার করা যাবে না।"; return
        }
        guard solo == nil else { monitorMessage="আগে End solo চাপুন।"; return }
        monitorDevice=input
        monitorDestinations=destinations
        monitorEnabled=true
        monitorMessage=nil
        monitorDB=min(-12,monitorDB)
        monitorTask=Task { [weak self] in
            let allowed=await service.authorize()
            guard !Task.isCancelled, let self else { return }
            guard allowed else {
                self.stopMonitor("মাইক অনুমতি দিন · … → Microphone Permission…"); return
            }
            do {
                let playback=try await Task.detached { try service.open(input,destinations) }.value
                guard !Task.isCancelled else { playback.close(); return }
                guard self.monitorEnabled, self.monitorRouteValid else {
                    playback.close()
                    self.stopMonitor("ডিভাইস বদলেছে। আবার Input Monitor চালু করুন।"); return
                }
                self.monitorSession=playback
                self.monitorTask=nil
                self.updateMonitorLevels()
            } catch {
                if !Task.isCancelled { self.stopMonitor(error.localizedDescription) }
            }
        }
    }
    private var monitorRouteValid:Bool {
        guard let input=chosenInput, let source=monitorDevice else { return false }
        return input.object==source.object && input.hardwareUID==source.hardwareUID &&
            input.inputs==source.inputs && input.rate==source.rate && input.members==source.members &&
            checkedOutputs==monitorDestinations && input.canMonitor(to:monitorDestinations)
    }
    private func updateMonitorLevels() {
        guard monitorEnabled else { return }
        guard monitorRouteValid else {
            stopMonitor("ইনপুট বা আউটপুট বদলেছে। আবার টিক দিন।"); return
        }
        guard let playback=monitorSession else { return }
        let delays=mix.delays(monitorDestinations)
        for (i,d) in monitorDestinations.enumerated() {
            let gain=mix.rooms.first(where:{ $0.matches(d) }).map { mix.gain($0) } ?? 0
            playback.set(i,gain:gain,delay:delays[d.uid] ?? 0)
        }
        playback.setMonitorGain(monitorDB)
    }
    func pollMonitor() {
        guard let playback=monitorSession else { return }
        guard playback.monitorHealthy && monitorRouteValid else {
            stopMonitor("ইনপুট বা আউটপুট সংযোগ বদলেছে। আবার টিক দিন।"); return
        }
        let counts=[playback.captured]+playback.frames
        let stalled=counts.contains(0) || zip(counts,monitorCounts).contains { $0 == $1 }
        monitorCounts=counts
        monitorMisses=stalled ? monitorMisses+1:0
        if monitorMisses>=5 {
            stopMonitor("অডিও ফ্রেম আসছে না। ইনপুট, সংযোগ ও মাইক অনুমতি দেখুন।"); return
        }
        monitorReady = !stalled
        monitorPeak=playback.monitorPeak
    }
    private let defaults: UserDefaults?
    private let login: LoginService?
    @Published var library=MixerLibrary() {
        didSet {
            if let data=try? JSONEncoder().encode(library) { defaults?.set(data,forKey:"AudioSync.library") }
            if library.shortcuts != oldValue.shortcuts { shortcutsChanged?() }
        }
    }
    var shortcutsChanged: (() -> Void)?
    @Published var unavailableSlots=Set<Int>()
    @Published var pendingGroup=false
    @Published var solo: SoloTarget? {
        didSet {
            guard solo != oldValue else { return }
            if solo != nil && monitorEnabled { stopMonitor("Solo চালু থাকায় Input Monitor বন্ধ হয়েছে।") }
            syncApps()
            updateLevels()
        }
    }
    struct RouteEdit {
        let client:AudioApp
        let previous:Set<String>?
        let applied:Set<String>?
    }
    @Published private(set) var lastRoute: RouteEdit?
    @Published var matrixOpen=true
    @Published var newSceneName=""
    @Published var deletingScene: UUID?
    @Published var reviewing: String?
    @Published var undoScene: Mix?
    @Published private(set) var loginStatus=SMAppService.Status.notRegistered
    @Published private(set) var loginError: String?
    private var waitingForLoginOutput=false
    var loginRequested: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }
    func refreshLogin() {
        guard let login else { return }
        let status=login.status()
        if status != loginStatus { loginStatus=status; loginError=nil }
        if waitingForLoginOutput && status != .enabled {
            waitingForLoginOutput=false
            requested=false
        }
    }
    func setLogin(_ enable: Bool) {
        guard let login else { return }
        refreshLogin()
        loginError=nil
        guard enable != loginRequested else { return }
        do {
            try login.request(enable)
            refreshLogin()
        } catch {
            refreshLogin()
            loginError=error.localizedDescription
        }
    }
    func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    var monitored: InputMix { mix.monitored(solo) }

    private let observe: Bool
    private let inventory: () -> [Endpoint]
    private let openPlayback: ([Endpoint], Bool, AppPlan, InputMix) throws -> Playback
    private var parked: Playback?
    private var masterPort: MasterPort?
    private var defaultOutputWatch: DefaultOutputWatch?
    private var receivingMaster=false
    @Published private(set) var masterLinked=false
    @Published private(set) var masterIssue=false
    var nativeAvailable:Bool { devices.contains { $0.uid==SystemOutput.nativeUID } }
    var nativeSelected:Bool { masterLinked || masterIssue }

    // Notifications deliver interactive changes. Polling also handles a HAL
    // restart, device replacement and a missed default-device notification.
    func bindMaster(_ id:AudioObjectID?,make:()->MasterPort?) {
        if masterPort?.id != id {
            masterPort?.close()
            masterPort=nil
        }
        if id != nil && masterPort==nil { masterPort=make() }
        guard let current=masterPort?.read(), current.volume.isFinite, (0...1).contains(current.volume) else {
            masterPort?.close()
            masterPort=nil
            if masterLinked { masterLinked=false }
            if masterIssue != (id != nil) { masterIssue=id != nil }
            return
        }
        if !masterLinked { masterLinked=true }
        if masterIssue { masterIssue=false }
        guard Float(mix.master) != current.volume || mix.muted != current.muted else { return }
        receivingMaster=true
        defer { receivingMaster=false }
        var next=mix
        next.master=Double(current.volume)
        next.muted=current.muted
        mix=next
    }
    private func syncMacVolume() {
        guard observe, !sleeping else { return }
        let id=MacVolume.current
        let selected=MacVolume.matches(id)
        bindMaster(selected ? id:nil) {
            MacVolume(id) { [weak self] in
                Task { @MainActor in self?.syncMacVolume() }
            }
        }
    }
    @Published var mix: Mix {
        didSet {
            guard mix != oldValue else { return }
            if !receivingMaster, let port=masterPort {
                let v=Float(mix.master)==Float(oldValue.master) ? nil:Float(mix.master)
                let m=mix.muted==oldValue.muted ? nil:mix.muted
                if (v != nil || m != nil) && !port.write(volume:v,muted:m) {
                    masterIssue=true
                    masterLinked=false
                }
            }
            if let data = try? JSONEncoder().encode(mix) {
                defaults?.set(data,forKey:"AudioSync.mix")
            }
            updateMonitorLevels()
            updateLevels(previousMix:oldValue)
            if let edit=lastRoute, mix.locks[edit.client.id] != nil || mix.levels[edit.client.id]?.outputs != edit.applied {
                lastRoute=nil
            }
            if mix.inputMix != oldValue.inputMix {
                syncApps()
                if requested && (active != oldValue.active(devices) || (active.isEmpty && mix.hasRoutes != oldValue.hasRoutes)) {
                    rebuild()
                }
            }
        }
    }
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var appMessage: String?
    private var preparing: AppPlan?
    private var appTask: Task<Void,Never>?
    private func cancelApps() {
        appTask?.cancel()
        appTask=nil
        preparing=nil
        (engine as? Engine)?.cancelWarmup()
        appMessage=nil
    }
    func refreshApps() {
        guard observe else { return }
        setApps(AudioApp.live(keeping:Set(mix.levels.keys).union(library.favorites.keys)))
    }
    func setApps(_ live: [AudioApp]) {
        if live != apps { apps=live; syncApps() }
    }
    private func syncApps(force: Bool = false) {
        guard let e=engine as? Engine else { return }
        let input=monitored
        let plan = AppPlan(apps,levels:input.levels,meterAll:true)
        e.updateApps(input,plan:plan)
        guard plan != preparing else { return }
        cancelApps()
        guard force || e.appPlan != plan else { return }
        preparing=plan
        appMessage="Connecting app audio…"
        appTask = Task {
            do {
                try await Task.sleep(nanoseconds:100_000_000)
                let candidate = try await Task.detached { try Tap(plan) }.value
                try Task.checkCancellation()
                guard engine === e else { return }
                try await e.install(candidate,mix:monitored)
                appMessage=nil
            } catch {
                guard !Task.isCancelled else { return }
                appMessage="Could not update app channels. Check outputs and retry Re-Sync. " + error.localizedDescription
            }
            preparing=nil
        }
    }
    @Published private(set) var devices = [Endpoint]()
    @Published private(set) var requested = false
    @Published private(set) var busy = false
    @Published private(set) var engine: Playback?
    @Published private(set) var quiet = false
    @Published private(set) var sending: Set<String> = []
    @Published private(set) var testing: String?
    @Published var error: String?
    @Published var notice: String?
    @Published var tab = "Guide"
    @Published var guideStep = 0
    @Published private(set) var systemOutput=SystemOutput.State.missing
    @Published private(set) var editingOutput=false
    @Published var confirmRemoval=false
    func editOutput(add: Bool) {
        guard observe, !editingOutput, !requested, !busy else { return }
        editingOutput=true
        error=nil
        Task {
            do {
                try await Task.detached {
                    if add { try SystemOutput.add() } else { try SystemOutput.remove() }
                }.value
            } catch { self.error=error.localizedDescription }
            editingOutput=false
            refresh()
        }
    }
    func inputPeak(_ id:String) -> Float? {
        guard engine != nil, let i=signals.sources.firstIndex(of:id), signals.raw.indices.contains(i+1) else { return nil }
        return signals.raw[i+1]
    }
    var checkedOutputs:[Endpoint] { connected.filter { mix.defaultIDs.contains($0.uid) } }
    @Published private(set) var pairRequests:[PairRequest]=[]
    @Published private(set) var trustedPhones:[TrustedPhone]=[]
    @Published private(set) var phoneServer:PhoneServer?
    @Published private(set) var phoneState=""
    @Published private(set) var phones:[Endpoint]=[]
    func sharePhones(_ enable:Bool) {
        phoneServer?.stop()
        phoneServer=nil
        pairRequests=[]
        trustedPhones=[]
        phoneState=""
        phones=[]
        refresh()
        guard enable, !sleeping else { return }
        do {
            let server=try PhoneServer()
            phoneServer=server
            phoneState="Starting…"
            server.start { [weak self,weak server] status,list,requests,trusted in
                Task { @MainActor in
                    guard let self, let server, self.phoneServer === server else { return }
                    self.phoneState=status
                    self.pairRequests=requests
                    self.trustedPhones=trusted
                    if self.phones != list { self.phones=list; self.refresh() }
                }
            }
        } catch { phoneState=error.localizedDescription }
    }
    var limitedApps:[String] {
        guard mix.hasRoutes && mix.allAppsTogether != true && mix.locks.isEmpty else { return [] }
        let checked=Set(checkedOutputs.map(\.uid))
        return mix.appRows(apps).compactMap { app in
            guard let ids=mix.levels[app.id]?.outputs, !checked.isSubset(of:ids) else { return nil }
            return app.name
        }
    }
    var silentChecked:[String] {
        guard engine != nil, !busy, solo == nil, signals.output>0.00001 else { return [] }
        return checkedOutputs.compactMap { device in
            guard !sending.contains(device.uid), (signals.rendered[device.uid] ?? 0)<0.00001,
                  let room=mix.rooms.first(where:{ $0.matches(device) }), mix.gain(room)>0 else { return nil }
            return room.title
        }
    }
    @Published private(set) var signals=SignalSnapshot()
    @Published private(set) var stalled=false
    func readMeters() {
        guard let e=engine else { return }
        let latest=e.snapshot
        stalled=signals.captured>0 && (signals.captured == latest.captured ||
            zip(signals.frames,latest.frames).contains { $0==$1 })
        signals=latest
    }
    var advice: String {
        if let error { return error }
        if let appMessage { return appMessage }
        if busy { return "Connecting… অপেক্ষা করুন।" }
        if monitorEnabled && !requested { return "Input Monitor · শুধু টিক দেওয়া স্পিকারগুলোতে ইনপুট যাবে।" }
        if !requested { return active.isEmpty ? "Outputs থেকে ডিভাইস বেছে Start Sync চাপুন।" : "Standby · শুধু সেটিংস সেভ হচ্ছে। শব্দ বদলাতে Start Sync চাপুন।" }
        if engine == nil { return "আউটপুট সংযুক্ত করুন অথবা Apps → Output দেখুন।" }
        if signals.errors>0 && (stalled || signals.captured==0) { return "অডিও চ্যানেলের ফরম্যাট মেলেনি। Re-Sync চাপুন।" }
        if stalled { return "অডিও ফ্রেম থেমেছে। Outputs → Re-Sync চাপুন।" }
        if signals.captured==0 { return "ক্যাপচারের প্রথম ফ্রেমের অপেক্ষা চলছে।" }
        if mix.muted || mix.master==0 { return "Master volume মিউট অথবা শূন্য।" }
        if signals.strongest < 0.00001 { return "ইনপুট নীরব। প্লেয়ার ও System Audio Permission দেখুন।" }
        if signals.mix < 0.00001 { return "ইনপুট আছে। Apps → Output, অ্যাপের মিউট ও Outputs → Online দেখুন।" }
        if signals.output < 0.00001 { return "মিক্স আছে। আউটপুটের ভলিউম, মিউট ও সংযোগ দেখুন।" }
        if !silentChecked.isEmpty {
            return "সিগন্যাল নেই — "+silentChecked.joined(separator:", ")+(limitedApps.isEmpty ? "। Test দিয়ে সংযোগ দেখুন।":"। Outputs → All apps বাছুন।")
        }
        return "আউটপুট বাফারে সিগন্যাল আছে। স্পিকারের নিজস্ব ভলিউমও দেখুন।"
    }
    @Published var soundID = ""
    @Published var wizard = false
    @Published var expandedRoom: String?
    @Published var countdown = 15
    @Published var recording = false
    @Published var progress = ""
    @Published var readings: [String:Reading] = [:]
    @Published var calError: String?
    @Published var verifying = false
    @Published var verification: Double?
    private var pending: Task<Void,Never>?
    private var session: Task<Void,Never>?
    private var testSession: Task<Void,Never>?
    private var microphone: Microphone?
    private var calibrationMic: String?
    private var timer: Timer?
    private var sleeping = false
    private var previous: [UInt64] = []
    private var lastCapture: UInt64 = 0
    private var idle = 0
    private var retries = 0
    private var lastResets: UInt32 = 0
    private var baselineOutput: UInt32 = 0
    private var stableTicks = 0

    var active: [Endpoint] { mix.active(devices) }
    // With sync on, removing the last checkmark must not release audio to the system default.
    private var holdOnLoss: Bool { requested }
    var microphones: [Endpoint] { devices.filter(\.mic) }
    var mic: Endpoint? {
        microphones.first { $0.uid == mix.micUID } ?? microphones.first { $0.name == "BY-V20" } ?? microphones.first
    }
    var next: Endpoint? { active.first { readings[$0.uid] == nil } }
    var connected: [Endpoint] { devices.filter(\.speaker) }
    var informationOnly: [Endpoint] { devices.filter { $0.listed && !$0.speaker } }
    @Published private(set) var macDefault: AudioObjectID=0
    var calibrated: Bool { mix.hasCalibration(active) }
    var status: String {
        if busy { return "Connecting…" }
        if engine != nil { return "Sync active" }
        if monitorEnabled { return monitorReady ? "Input live":"Opening input…" }
        if requested { return "Waiting for outputs" }
        return "Standby"
    }
    var outputID: UInt32 { HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0)) }

    init(defaults: UserDefaults? = .standard, inventory: @escaping () -> [Endpoint] = HAL.devices,
         observe: Bool = true, login: LoginService? = nil, monitor: MonitorService? = nil,
         openPlayback: @escaping ([Endpoint], Bool, AppPlan, InputMix) throws -> Playback = { try Engine($0,separate:$1,plan:$2,mix:$3) }) {
        self.observe=observe
        self.login=login ?? (observe ? .mac:nil)
        self.monitorService=monitor ?? (observe ? .mac:nil)
        self.defaults=defaults
        self.inventory=inventory
        self.openPlayback=openPlayback
        let saved = defaults?.data(forKey:"AudioSync.mix")
        var restored = saved.flatMap { try? JSONDecoder().decode(Mix.self,from:$0) } ?? Mix()
        restored.prepareForLaunch(inventory())
        mix=restored
        monitorUID=defaults?.string(forKey:"AudioSync.monitorUID") ?? ""
        if let data=defaults?.data(forKey:"AudioSync.library"),
           let saved=try? JSONDecoder().decode(MixerLibrary.self,from:data) { library=saved }
        if library.measurements.isEmpty, let date=restored.rooms.compactMap(\.measuredAt).max() {
            var values=[String:Double]()
            for room in restored.rooms where room.measuredAt==date { values[room.id]=room.measured }
            if !values.isEmpty {
                library.measurements=[SyncMeasurement(date:date,mic:"",values:values)]
            }
        }
        refreshLogin()
        refresh()
        if observe { startObserving() }
        // Only a fresh launch can request auto-sync. Polls, approval changes and
        // reopening the window must never undo a user's Stop Sync.
        if loginStatus == .enabled {
            if !active.isEmpty || mix.hasRoutes {
                startSync()
            } else if !mix.defaultIDs.isEmpty {
                // Login may precede Bluetooth discovery. Wait without capturing
                // system sound or choosing an unrelated device.
                waitingForLoginOutput=true
                requested=true
            }
        }
    }
    private func startObserving() {
        defaultOutputWatch=DefaultOutputWatch { [weak self] in
            Task { @MainActor in self?.syncMacVolume() }
        }
        syncMacVolume()
        refreshApps()
        var tick = 0
        timer = Timer.scheduledTimer(withTimeInterval:0.4,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.syncMacVolume()
                tick = (tick+1)%5
                if !self.sleeping && (tick == 0 || (tick == 2 && !self.mix.levels.isEmpty)) { self.refreshApps() }
                if tick == 0 { self.refreshLogin() }
                if tick == 0 || self.engine?.routeChanged == true { self.refresh() }
                self.pollMonitor()
                self.readMeters()
                let signal = self.engine?.sending ?? []
                if signal != self.sending { self.sending = signal }
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(sleepNow),name:NSWorkspace.willSleepNotification,object:nil)
        center.addObserver(self,selector:#selector(wakeUp),name:NSWorkspace.didWakeNotification,object:nil)
    }
    @objc func sleepNow() {
        stopMonitor()
        sleeping=true
        sharePhones(false)
        bindMaster(nil) { nil }
        testSession?.cancel()
        rebuild()
    }
    @objc func wakeUp() {
        sleeping=false
        syncMacVolume()
        refreshApps()
        refresh()
        if requested && !busy { rebuild() }
    }
    func title(_ id: String) -> String { mix.rooms.first { $0.id == id }?.title ?? "Speaker" }
    func refresh() {
        guard !sleeping && !busy else { return }
        let prior = active
        let all=inventory()+phones
        if observe {
            let state=SystemOutput.inspect(all)
            if state != systemOutput { systemOutput=state }
        }
        let current=outputID
        if current != macDefault { macDefault=current }
        let now = all.filter { $0.listed || $0.mic || $0.monitorInput }
        if now != devices {
            devices = now
            mix.discover(now)
            updateMonitorLevels()
            if wizard, let calibrationMic, mic?.uid != calibrationMic {
                endWizard()
                error="Microphone changed. Start a new calibration using the same mic for every room."
            }
        }
        guard requested else { return }
        if active != prior || engine?.routeChanged == true || (engine != nil && outputID != baselineOutput) {
            notice = "Audio route changed. Check timing again after reconnecting."
            retries = 0
            rebuild()
            return
        }
        guard let e = engine else { return }
        let counts = e.frames
        let frozen = counts.contains(0) || zip(previous,counts).contains { $0 == $1 }
        let inputStopped = lastCapture == e.captured
        if !previous.isEmpty && (frozen || inputStopped || e.resets &- lastResets > 3) {
            if retries < 1 {
                retries += 1
                notice = "Audio interrupted. Retrying with independent outputs."
                if inputStopped && holdOnLoss {
                    syncApps(force:true)
                } else {
                    rebuild(separate:true,replaceTap:inputStopped)
                }
            } else {
                if holdOnLoss {
                    cancelApps()
                    endWizard()
                    e.park()
                    parked=e
                    engine=nil
                    sending=[]
                    error="Stream interrupted. Check outputs and retry Re-Sync."
                } else {
                    stop()
                    error = "No steady audio stream. Check output connections and System Audio Recording permission, then start again."
                }
            }
            return
        }
        previous = counts
        lastResets = e.resets
        lastCapture = e.captured
        stableTicks += 1
        if stableTicks > 15 { retries = 0 }
        idle = e.level < 0.00001 ? idle+1:0
        quiet = idle >= 4
    }
    func toggle() {
        if requested { stop(); return }
        startSync()
    }
    private func startSync() {
        syncMacVolume()
        guard !active.isEmpty || mix.hasRoutes else { return }
        // Remember even an unchanged, explicitly started routing mode.
        if let data=try? JSONEncoder().encode(mix) { defaults?.set(data,forKey:"AudioSync.mix") }
        notice=nil
        retries=0
        refreshApps()
        requested=true
        rebuild()
    }
    func stop() {
        stopMonitor()
        waitingForLoginOutput=false
        requested=false
        notice=nil
        rebuild()
        solo=nil
    }
    func rebuild(separate: Bool = false, replaceTap: Bool = false, forceCapture: Bool = false) {
        cancelApps()
        endWizard()
        pending?.cancel()
        testSession?.cancel()
        error=nil
        quiet=false
        busy=false
        previous=[]
        signals=SignalSnapshot()
        stalled=false
        idle=0
        stableTicks=0
        lastCapture=0
        lastResets=0
        let current=engine ?? parked
        parked=nil
        engine=nil
        sending=[]
        let list = active
        guard requested && !sleeping else { current?.close(); return }
        if waitingForLoginOutput {
            refreshLogin()
            guard requested, !list.isEmpty else { return }
            waitingForLoginOutput=false
            syncMacVolume()
            refreshApps()
        }
        if list.isEmpty && (current != nil || !holdOnLoss) {
            // Releasing the muted tap on unplug could expose playback on Mac speakers.
            if let current, holdOnLoss {
                current.park()
                parked=current
                notice="Audio held. Connect a saved output or edit app routes."
            } else { current?.close() }
            return
        }
        busy=true
        let openPlayback = self.openPlayback
        let inputMix=monitored, plan=AppPlan(apps,levels:inputMix.levels,meterAll:true)
        let previousTask = pending
        pending = Task {
            await previousTask?.value
            guard !Task.isCancelled else { return }
            do {
                try await Task.sleep(nanoseconds:220_000_000)
                let newEngine = try await Task.detached(priority:.userInitiated) {
                    if let current, !replaceTap {
                        try current.connect(list,separate:separate)
                        return current
                    }
                    current?.close()
                    return try openPlayback(list,separate,plan,inputMix)
                }.value
                guard !Task.isCancelled else { newEngine.close(); return }
                if list.isEmpty {
                    newEngine.park()
                    parked=newEngine
                    busy=false
                    notice="Audio held. Connect a saved output or edit app routes."
                    return
                }
                baselineOutput=outputID
                engine=newEngine
                updateLevels()
                syncApps(force:forceCapture)
                busy=false
                if list.count>1 && newEngine.independent { notice = "Independent outputs · clock correction on" }
            } catch {
                guard !Task.isCancelled else { current?.close(); return }
                busy=false
                // An unplug during the async reconnect can invalidate its device snapshot.
                // Keep the existing tap muted while we re-read the available outputs.
                if let current, !replaceTap, holdOnLoss {
                    current.park()
                    parked=current
                    self.error="Audio held. Check the output and retry Re-Sync. \(error.localizedDescription)"
                    refresh()
                    return
                }
                current?.close()
                requested=false
                self.error=error.localizedDescription
            }
        }
    }
    func updateLevels(previousMix: Mix? = nil) {
        guard let engine else { return }
        let ds=mix.delays(engine.speakers)
        for (i,d) in engine.speakers.enumerated() {
            if let room=mix.rooms.first(where:{ $0.id == d.uid }) {
                let tone = mix.effectiveTone(room)
                let prior = previousMix.flatMap { old in old.rooms.first { $0.id == d.uid }.map { old.effectiveTone($0) } }
                if prior != tone { engine.setTone(i,tone:tone) }
                var gain=mix.gain(room)
                if case .output(let uid)? = solo, uid != d.uid { gain=0 }
                engine.set(i,gain:gain,delay:ds[d.uid] ?? 0)
            }
        }
    }
    func test(_ uid: String) {
        guard testing == nil, !busy, !wizard, solo == nil, !monitorEnabled,
              let room=mix.rooms.first(where: { $0.id == uid }),
              let d=devices.first(where: { room.matches($0) }) else { return }
        error=nil
        let gain=mix.gain(room)
        guard gain>0 else { error="Unmute and raise the level to test this speaker."; return }
        testing=uid
        testSession = Task {
            defer { testing=nil }
            do {
                if let e=engine, let index=e.speakers.firstIndex(where:{ $0.uid==uid }) {
                    e.ping(index,when:ASClock()+0.20,count:1,delayed:false)
                    try await Task.sleep(nanoseconds:800_000_000)
                } else {
                    let tmp=try Engine([d],systemAudio:false)
                    defer { tmp.close() }
                    tmp.set(0,gain:gain,delay:0)
                    tmp.ping(0,when:ASClock()+0.65)
                    try await Task.sleep(nanoseconds:1_500_000_000)
                }
            } catch is CancellationError {} catch { self.error=error.localizedDescription }
        }
    }
    func beginWizard() {
        guard engine != nil, solo == nil else { return }
        if monitorEnabled { stopMonitor("ক্যালিব্রেশনের সময় Input Monitor বন্ধ থাকবে।") }
        readings=[:]
        verifying=false
        verification=nil
        calibrationMic=nil
        calError=nil
        wizard=true
    }
    func endWizard() {
        session?.cancel()
        microphone?.close()
        microphone=nil
        engine?.calibration(false)
        wizard=false
        recording=false
        progress=""
    }
    func collect(countdown: Int) {
        guard let e=engine, let d=next, let index=e.speakers.firstIndex(where:{$0.uid==d.uid}),
              let input=mic, !recording else { return }
        guard let room=mix.rooms.first(where:{$0.id==d.uid}), mix.gain(room)>0 else {
            calError="Unmute this room and the master volume before measuring."
            return
        }
        calError=nil
        recording=true
        calibrationMic=input.uid
        progress="Checking microphone access…"
        session = Task {
            defer {
                if !Task.isCancelled {
                    recording=false
                    microphone?.close()
                    microphone=nil
                    e.calibration(false)
                    progress=""
                }
            }
            do {
                let allowed = await AVCaptureDevice.requestAccess(for:.audio)
                try Task.checkCancellation()
                guard allowed else { throw AudioFailure("Allow Microphone in Privacy & Security, or use manual delays.") }
                e.calibration(true)
                if countdown>0 {
                    for left in (1...countdown).reversed() {
                        progress="Move the mic into position · \(left)s"
                        try await Task.sleep(nanoseconds:1_000_000_000)
                    }
                }
                progress="Listening for three tones…"
                let mic=try Microphone(input)
                microphone=mic
                let origin=ASClock()+0.55
                e.ping(index,when:origin,count:3,delayed:verifying)
                try await Task.sleep(nanoseconds:5_650_000_000)
                let (samples,rate,start)=try mic.finish(at:origin)
                microphone=nil
                progress="Checking consistency…"
                let result = try await Task.detached {
                    try Calibration.measure(samples,rate:rate,start:start)
                }.value
                try Task.checkCancellation()
                readings[d.uid]=result
                if next == nil && verifying {
                    let values=readings.values.map(\.ms)
                    verification=(values.max() ?? 0)-(values.min() ?? 0)
                    if !library.measurements.isEmpty { library.measurements[0].verifiedGap=verification }
                }
            } catch is CancellationError {} catch {
                if !Task.isCancelled { calError=error.localizedDescription }
            }
        }
    }
    func applyCalibration() {
        guard next == nil, !verifying, !readings.isEmpty else { return }
        do {
            let values=readings.mapValues(\.ms)
            try mix.apply(values)
            let measurement=SyncMeasurement(date:Date(),mic:calibrationMic ?? "",values:values)
            library.measurements=[measurement]+Array(library.measurements.prefix(1))
            notice="Room delays saved. Recheck after moving a speaker."
            readings=[:]
            verifying=true
            calError=nil
        } catch { calError=error.localizedDescription }
    }
}

extension Controller {
    var editable: Bool { !busy && !wizard && testing == nil && !editingOutput }
    var clients: [AudioApp] {
        var rows=mix.appRows(apps)
        for (id,name) in library.favorites where !rows.contains(where:{ $0.id==id }) {
            rows.append(AudioApp(id:id,name:name,processes:[]))
        }
        return rows.sorted {
            let a=library.favorites[$0.id] != nil, b=library.favorites[$1.id] != nil
            if a != b { return a }
            if $0.processes.isEmpty != $1.processes.isEmpty { return !$0.processes.isEmpty }
            return $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    func favorite(_ client:AudioApp) {
        if library.favorites[client.id] == nil { library.favorites[client.id]=client.name }
        else {
            assign(nil,to:.mute(client.id))
            library.favorites[client.id]=nil
        }
    }
    func assign(_ slot:Int?, to action:MixerShortcut) {
        var values=library.shortcuts.filter { $0.value != action }
        if let slot, (1...9).contains(slot) {
            guard values[slot] == nil else { error="Shortcut already in use."; return }
            values[slot]=action
        }
        library.shortcuts=values
    }
    func runShortcut(_ slot:Int) {
        guard editable, let action=library.shortcuts[slot] else { return }
        switch action {
        case .mute(let id):
            guard let name=library.favorites[id] else { return }
            var level=mix.levels[id] ?? AppLevel()
            level.name=name
            level.muted.toggle()
            mix.setApp(id,level)
        case .scene(let id):
            if let scene=library.scenes.first(where:{ $0.id==id }) { recall(scene) }
        }
    }

    func saveScene(_ title:String) {
        let label=String(title.trimmingCharacters(in:.whitespacesAndNewlines).prefix(48))
        guard editable, !label.isEmpty else { return }
        guard !library.scenes.contains(where:{ $0.name.caseInsensitiveCompare(label) == .orderedSame }) else {
            error="Scene name already exists. Choose Update to replace it."
            return
        }
        library.scenes.append(MixerScene(name:label,mix:mix))
    }
    func removeScene(_ id:UUID) {
        assign(nil,to:.scene(id))
        library.scenes.removeAll { $0.id==id }
    }
    func recall(_ scene:MixerScene, undo:Bool=false) {
        guard editable else { return }
        let next=scene.restored(over:mix)
        guard compatible(next) else { return }
        if monitorEnabled { stopMonitor("Scene বদলেছে। Input Monitor আবার চালু করুন।") }
        undoScene=undo ? nil : mix
        lastRoute=nil
        pendingGroup=false
        mix=next
        solo=nil
        if !mix.locks.isEmpty { notice="Private listening stays locked across scenes." }
        if tab == "Scenes" { tab="Outputs" }
    }
    func compatible(_ next:Mix) -> Bool {
        if Endpoint.overlaps(next.active(devices)) {
            error="Choose the speaker group or its members. Check Outputs and app routes."
            return false
        }
        return true
    }
    func groupMode(_ together:Bool, confirmed:Bool=false) {
        if together && !mix.locks.isEmpty && !confirmed { pendingGroup=true; return }
        pendingGroup=false
        var next=mix
        next.allAppsTogether=together
        if compatible(next) { mix=next }
    }
    func pin(_ client:AudioApp, to uid:String?) {
        guard editable else { return }
        if let uid, !connected.contains(where:{ $0.uid==uid && $0.supportsHeadphones }) { return }
        var next=mix
        var locks=next.locks
        let old=locks[client.id]
        locks[client.id]=uid
        next.privateOutputs=locks
        var level=next.levels[client.id] ?? AppLevel()
        level.name=client.name
        // On unlock retain the headphone destination until the user edits it.
        if uid == nil, let old {
            level.outputs=[old]
            next.allAppsTogether=false
        }
        next.setApp(client.id,level)
        if compatible(next) { mix=next }
    }
    func changeRoute(_ client:AudioApp, device:String?) {
        guard editable, mix.locks[client.id] == nil, mix.allAppsTogether != true else { return }
        if let device, !connected.contains(where:{$0.uid==device}),
           !(mix.levels[client.id]?.outputs ?? mix.defaultIDs).contains(device) { return }
        var next=mix
        if let device { next.toggleRoute(client,device:device) }
        else {
            var level=next.levels[client.id] ?? AppLevel()
            level.outputs=nil
            next.setApp(client.id,level)
        }
        if compatible(next) {
            lastRoute=RouteEdit(client:client,previous:mix.levels[client.id]?.outputs,applied:next.levels[client.id]?.outputs)
            mix=next
        }
    }
    var canUndoRoute:Bool {
        guard let edit=lastRoute, editable, mix.allAppsTogether != true else { return false }
        return mix.locks[edit.client.id] == nil && mix.levels[edit.client.id]?.outputs == edit.applied
    }
    func undoRoute() {
        guard let edit=lastRoute, canUndoRoute else { return }
        var next=mix
        var level=next.levels[edit.client.id] ?? AppLevel()
        level.name=edit.client.name
        level.outputs=edit.previous
        next.setApp(edit.client.id,level)
        if compatible(next) { lastRoute=nil; mix=next }
    }
    func soloName(_ target:SoloTarget) -> String {
        switch target {
        case .app(let key): return clients.first { $0.id==key }?.name ?? key
        case .output(let uid): return title(uid)
        }
    }
    func whySilent(_ room:Room) -> String {
        guard connected.contains(where:room.matches) else { return "Offline · এই ডিভাইসটি আবার সংযুক্ত করুন।" }
        if let error { return error }
        if monitorEnabled && checkedOutputs.contains(where:room.matches) {
            if mix.gain(room)==0 { return "Master অথবা স্পিকারের ভলিউম মিউট বা শূন্য।" }
            if !monitorReady { return "Input Monitor সংযোগের অপেক্ষায়।" }
            if monitorPeak>0.00001 { return "ইনপুট সিগন্যাল আছে। Gain ও স্পিকারের ভলিউম দেখুন।" }
            if !requested { return "ইনপুট নীরব। মাইকের গেইন ও সংযোগ দেখুন।" }
        }
        if !requested { return "Standby · Start Sync চাপুন।" }
        if busy { return "Connecting…" }
        if mix.muted || mix.master==0 { return "Master মিউট অথবা শূন্য।" }
        if room.muted || room.volume==0 { return "এই স্পিকারের ভলিউম মিউট অথবা শূন্য।" }
        if case .output(let id)? = solo, id != room.id { return "Solo → "+title(id) }
        if let solo, case .app(let id)=solo, !(monitored.levels[id]?.outputs ?? []).contains(room.id) {
            return "Solo → "+soloName(solo)+" · এই আউটপুটে রুট নেই।"
        }
        if stalled { return "অডিও ফ্রেম থেমেছে। Re-Sync চাপুন।" }
        if (signals.rendered[room.id] ?? 0)>0.00001 { return "Output বাফারে সিগন্যাল আছে। স্পিকারের নিজস্ব ভলিউম পরীক্ষা করুন।" }
        let input=monitored
        let live=apps.filter { (inputPeak($0.id) ?? 0)>0.00001 }
        var blocked=[String]()
        for app in live {
            let level=input.levels[app.id] ?? AppLevel()
            let destinations=level.outputs ?? input.defaults
            if level.gain==0 { blocked.append(app.name+" · muted / 0%") }
            else if !destinations.contains(room.id) {
                let names=destinations.sorted().map { title($0) }.joined(separator:", ")
                blocked.append(app.name+" → "+(names.isEmpty ? "No outputs":names))
            } else { return "ইনপুট ও রুট আছে। Live মিটার, Re-Sync ও স্পিকারের Test দেখুন।" }
        }
        if !blocked.isEmpty { return blocked.joined(separator:" · ") }
        if !active.contains(where:room.matches) { return "কোনো রুট নেই। Outputs বা Apps থেকে বাছুন।" }
        return advice
    }
}
