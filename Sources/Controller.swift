import AppKit
import AVFoundation
import SwiftUI

@MainActor final class Controller: ObservableObject {
    @Published var mix: Mix {
        didSet {
            guard mix != oldValue else { return }
            if let data = try? JSONEncoder().encode(mix) {
                UserDefaults.standard.set(data,forKey:"AudioSync.mix")
            }
            updateLevels()
            if mix.rooms.filter(\.selected).map(\.id) != oldValue.rooms.filter(\.selected).map(\.id) {
                if requested { rebuild() }
            }
        }
    }
    @Published private(set) var devices = [Endpoint]()
    @Published private(set) var requested = false
    @Published private(set) var busy = false
    @Published private(set) var engine: Engine?
    @Published private(set) var quiet = false
    @Published private(set) var sending: Set<String> = []
    @Published private(set) var testing: String?
    @Published var error: String?
    @Published var notice: String?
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
    var microphones: [Endpoint] { devices.filter(\.mic) }
    var mic: Endpoint? {
        microphones.first { $0.uid == mix.micUID } ?? microphones.first { $0.name == "BY-V20" } ?? microphones.first
    }
    var next: Endpoint? { active.first { readings[$0.uid] == nil } }
    var connected: [Endpoint] { devices.filter(\.speaker) }
    var calibrated: Bool { mix.hasCalibration(active) }
    var status: String {
        if busy { return "Connecting…" }
        if engine != nil { return "Sync active" }
        if requested { return "Waiting for speakers" }
        return "Standby"
    }
    var outputID: UInt32 { HAL.value(HAL.system,kAudioHardwarePropertyDefaultOutputDevice,UInt32(0)) }

    init() {
        let saved = UserDefaults.standard.data(forKey:"AudioSync.mix")
        mix = saved.flatMap { try? JSONDecoder().decode(Mix.self,from:$0) } ?? Mix()
        refresh()
        var tick = 0
        timer = Timer.scheduledTimer(withTimeInterval:0.4,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                tick = (tick+1)%5
                if tick == 0 { self.refresh() }
                let signal = self.engine?.sending ?? []
                if signal != self.sending { self.sending = signal }
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(sleepNow),name:NSWorkspace.willSleepNotification,object:nil)
        center.addObserver(self,selector:#selector(wakeUp),name:NSWorkspace.didWakeNotification,object:nil)
    }
    @objc private func sleepNow() {
        sleeping=true
        testSession?.cancel()
        rebuild()
    }
    @objc private func wakeUp() {
        sleeping=false
        refresh()
        if requested && !busy { rebuild() }
    }
    func title(_ id: String) -> String { mix.rooms.first { $0.id == id }?.title ?? "Speaker" }
    func refresh() {
        guard !sleeping && !busy else { return }
        let prior = active
        let now = HAL.devices().filter { $0.speaker || $0.mic }
        if now != devices {
            devices = now
            mix.discover(now)
            if wizard, let calibrationMic, mic?.uid != calibrationMic {
                endWizard()
                error="Microphone changed. Start a new calibration using the same mic for every room."
            }
        }
        guard requested else { return }
        if active != prior || (engine != nil && outputID != baselineOutput) {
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
                rebuild(separate:true,replaceTap:inputStopped)
            } else {
                stop()
                error = "No steady audio stream. Check Bluetooth and System Audio Recording permission, then start again."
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
        guard !active.isEmpty else { return }
        notice=nil
        retries=0
        requested=true
        rebuild()
    }
    func stop() {
        requested=false
        notice=nil
        rebuild()
    }
    func rebuild(separate: Bool = false, replaceTap: Bool = false) {
        endWizard()
        pending?.cancel()
        testSession?.cancel()
        error=nil
        quiet=false
        busy=false
        previous=[]
        idle=0
        stableTicks=0
        lastCapture=0
        lastResets=0
        let current=engine
        engine=nil
        sending=[]
        let list = active
        guard requested && !sleeping && !list.isEmpty else { current?.close(); return }
        busy=true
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
                    return try Engine(list,separate:separate)
                }.value
                guard !Task.isCancelled else { newEngine.close(); return }
                baselineOutput=outputID
                engine=newEngine
                updateLevels()
                busy=false
                if list.count>1 && newEngine.independent { notice = "Independent outputs · clock correction on" }
            } catch {
                current?.close()
                guard !Task.isCancelled else { return }
                busy=false
                requested=false
                self.error=error.localizedDescription
            }
        }
    }
    func updateLevels() {
        guard let engine else { return }
        let ds=mix.delays(engine.speakers)
        for (i,d) in engine.speakers.enumerated() {
            if let room=mix.rooms.first(where:{ $0.id == d.uid }) {
                engine.set(i,gain:mix.gain(room),delay:ds[d.uid] ?? 0)
            }
        }
    }
    func test(_ uid: String) {
        guard testing == nil, !busy, !wizard,
              let room=mix.rooms.first(where: { $0.id == uid }),
              let d=devices.first(where: { $0.uid == uid }) else { return }
        error=nil
        let gain=mix.gain(room)
        guard gain>0 else { error="Unmute and raise the level to test this speaker."; return }
        testing=uid
        testSession = Task {
            defer { testing=nil }
            do {
                if let e=engine, let index=e.speakers.firstIndex(where:{ $0.uid==uid }) {
                    e.ping(index)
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
        guard engine != nil else { return }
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
                }
            } catch is CancellationError {} catch {
                if !Task.isCancelled { calError=error.localizedDescription }
            }
        }
    }
    func applyCalibration() {
        guard next == nil, !verifying, !readings.isEmpty else { return }
        do {
            try mix.apply(readings.mapValues(\.ms))
            notice="Room delays saved. Recheck after moving a speaker."
            readings=[:]
            verifying=true
            calError=nil
        } catch { calError=error.localizedDescription }
    }
}
