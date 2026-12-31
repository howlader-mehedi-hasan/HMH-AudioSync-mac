import AppKit
import ServiceManagement
import SwiftUI

private let sea = Color(nsColor: NSColor(name:nil) { a in
    a.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        ? NSColor(srgbRed:0.28,green:0.86,blue:0.76,alpha:1)
        : NSColor(srgbRed:0.00,green:0.43,blue:0.41,alpha:1)
})

private struct SmallButton: View {
    @Environment(\.controlSize) private var size
    let icon: String
    let label: String
    let action: () -> Void
    init(_ icon: String, _ label: String, action: @escaping () -> Void) {
        self.icon=icon; self.label=label; self.action=action
    }
    var body: some View {
        Button(action:action) {
            let edge: CGFloat = size == .small ? 22 : 28
            Image(systemName:icon).font(.system(size:size == .small ? 13:15,weight:.medium))
                .frame(width:edge,height:edge).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

private struct Level: View {
    @Binding var volume: Double
    @Binding var muted: Bool
    let label: String
    var body: some View {
        HStack(spacing:8) {
            SmallButton(muted || volume == 0 ? "speaker.slash.fill":"speaker.wave.2.fill",
                        (muted ? "Unmute ":"Mute ")+label) { muted.toggle() }
                .foregroundStyle(muted ? .orange:sea)
            Slider(value:$volume,in:0...1) { Text(label+" volume") }
                .labelsHidden().tint(sea).opacity(muted ? 0.45:1)
            Text("\(Int((volume*100).rounded()))%")
                .font(.system(size:13,weight:.semibold,design:.rounded))
                .monospacedDigit().frame(width:42,alignment:.trailing)
                .foregroundStyle(muted ? .secondary:.primary)
        }
    }
}

private struct RoomRow: View {
    @ObservedObject var app: Controller
    @Binding var room: Room
    let tray: Bool
    var expanded: Bool { app.expandedRoom == room.id }
    var endpoint: Endpoint? { app.connected.first { room.matches($0) } }
    var used: Bool { app.active.contains { $0.uid == room.id } }
    var compact: Bool { !expanded && tray }
    var delay: Double { app.mix.delays(app.active)[room.id] ?? room.manual ?? 0 }
    var manual: Binding<Double> {
        Binding(get:{delay.rounded()},set:{room.manual=min(1000,max(0,$0.rounded()))})
    }
    var rowLabel: String {
        guard endpoint != nil else { return "Offline" }
        if used { return String(format:room.selected ? "+%.0f ms" : "App · +%.0f ms",delay) }
        return "Connected"
    }
    var body: some View {
        VStack(alignment:.leading,spacing:tray ? 4:7) {
            HStack(spacing:tray ? 5:9) {
                Toggle("Include "+room.title,isOn:Binding(get:{ room.selected },set:{ selected in
                    var next=app.mix
                    next.choose(room.id,selected:selected,devices:app.connected)
                    if selected && Endpoint.overlaps(next.active(app.connected)) {
                        app.error="Choose All apps first. An app already uses this group or a member."
                    } else { app.error=nil; app.mix=next }
                }))
                    .toggleStyle(.checkbox).labelsHidden().tint(sea)
                    .disabled(app.busy || (endpoint == nil && !room.selected))
                    .accessibilityLabel("Include "+room.title)
                if compact {
                    Button { app.expandedRoom=room.id } label: {
                        Text(room.title).lineLimit(1).minimumScaleFactor(0.8).font(.system(size:13,weight:.semibold))
                    }.buttonStyle(.plain).help(room.title+" · "+rowLabel)
                    if endpoint?.phone == nil && endpoint?.object == app.macDefault { Image(systemName:"desktopcomputer").foregroundStyle(sea).help("Mac default") }
                    if endpoint == nil {
                        Text("Offline").font(.caption).foregroundStyle(.secondary)
                    } else if !used {
                        Text((room.kind ?? .bluetooth).rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                VStack(alignment:.leading,spacing:3) {
                    Text(room.title).lineLimit(1).font(.system(size:14,weight:.semibold)).help(room.title)
                    HStack(spacing:5) {
                        Circle().fill(endpoint == nil ? Color.secondary:sea).frame(width:6,height:6)
                        Text((room.kind ?? .bluetooth).rawValue)
                        Text("·").accessibilityHidden(true)
                        Text(rowLabel).monospacedDigit()
                        if let endpoint, endpoint.object == app.macDefault {
                            Text("· Mac default").foregroundStyle(sea)
                        } else if endpoint != nil,used {
                            Text("·").accessibilityHidden(true)
                            Text(room.manual != nil ? "Manual":(app.calibrated ? "Calibrated":"Estimated"))
                        }
                    }.font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.82)
                }
                }
                Spacer(minLength:0)
                if compact && used {
                    Slider(value:$room.volume,in:0...1) { Text(room.title+" volume") }
                        .labelsHidden().frame(width:62).opacity(room.muted ? 0.45:1)
                        .help("\(Int((room.volume*100).rounded()))%")
                    SmallButton(room.muted ? "speaker.slash.fill":"speaker.wave.2.fill",(room.muted ? "Unmute ":"Mute ")+room.title) { room.muted.toggle() }
                        .foregroundStyle(room.muted ? .orange:sea)
                }
                if app.sending.contains(room.id) {
                    Image(systemName:"waveform").foregroundStyle(sea)
                        .help("Audio signal sent to this output")
                        .accessibilityLabel("Sending audio to "+room.title)
                }
                Button { app.test(room.id) } label: {
                    if tray { Image(systemName:app.testing==room.id ? "waveform":"play.fill") }
                    else { Label(app.testing==room.id ? "Playing":"Test",systemImage:"waveform") }
                }.buttonStyle(.bordered).controlSize(.small)
                    .disabled(endpoint==nil || app.busy || app.testing != nil || app.solo != nil || app.monitorEnabled)
                    .help("Test "+room.title).accessibilityLabel("Test "+room.title)
                SmallButton(expanded ? "chevron.up":"slider.horizontal.3","Adjust "+room.title) {
                    withAnimation(.easeInOut(duration:0.14)) { app.expandedRoom = expanded ? nil : room.id }
                }
            }
            if endpoint != nil && !compact {
                Level(volume:$room.volume,muted:$room.muted,label:room.title)
            }
            if endpoint?.kind == .virtual && (used || expanded) {
                Text("Virtual output · audio may be read by a recording app.").foregroundStyle(.orange).font(.caption)
            }
            if expanded {
                Divider()
                HStack {
                    if used { SoloButton(app:app,target:.output(room.id)) }
                    Button("Why silent?") { app.reviewing=app.reviewing==room.id ? nil:room.id }
                    Button("Edit route") { app.tab="Apps" }.buttonStyle(.link)
                }
                if app.reviewing==room.id {
                    Text(app.whySilent(room)).font(.callout).fixedSize(horizontal:false,vertical:true)
                }
                TextField("Room or speaker name",text:$room.alias).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Room name")
                HStack {
                    Text(room.name).lineLimit(1)
                    Spacer()
                    if let d=endpoint {
                        Text(String(format:"%.1f kHz · %.0f ms reported",d.rate/1000,d.latency))
                    }
                }.font(.caption).foregroundStyle(.secondary)
                if endpoint != nil && used {
                    HStack {
                        Text("Delay").fontWeight(.medium)
                        Spacer()
                        Text("\(Int(delay.rounded())) ms").monospacedDigit()
                        Stepper("Adjust delay by 1 ms",value:manual,in:0...1000,step:1).labelsHidden()
                        Button("Reset") { room.manual=nil }.disabled(room.manual == nil)
                    }
                    HStack {
                        Button("−10") { manual.wrappedValue=delay.rounded()-10 }
                        Slider(value:manual,in:0...1000) { Text("Delay in milliseconds") }.labelsHidden()
                        Button("+10") { manual.wrappedValue=delay.rounded()+10 }
                    }
                    Button("EQ and balance…") { app.soundID=room.id; app.tab="Sound" }
                        .buttonStyle(.link)
                    if room.measured != nil {
                        Button("Use reported timing") { room.measured=nil; room.measuredAt=nil; room.manual=nil }
                            .buttonStyle(.link).help("Use device estimates for the group until all rooms are calibrated again")
                    }
                } else if endpoint == nil {
                    if app.mix.explicitIDs.contains(room.id) {
                        Text("Saved in Apps. Remove that route before forgetting this output.").font(.caption)
                    } else {
                        Button("Forget saved speaker") {
                            let id=room.id
                            if app.soundID==id { app.soundID="" }
                            app.mix.rooms.removeAll { $0.id==id }
                        }
                    }
                } else {
                    Text("Select this speaker to adjust timing.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(.horizontal,tray ? 6:10).padding(.vertical,compact ? 3:7)
            .background(.background.opacity(0.57),in:RoundedRectangle(cornerRadius:tray ? 8:16))
            .overlay(RoundedRectangle(cornerRadius:tray ? 8:16).strokeBorder(used ? sea.opacity(0.35):.secondary.opacity(0.12)))
    }
}

private struct OutputChooser: View {
    @ObservedObject var app: Controller
    @Binding var level: AppLevel
    let client: AudioApp
    var choices: [String] {
        let saved=level.outputs ?? []
        let listed=app.mix.roomIDs(app.connected,online:true) + app.mix.roomIDs(app.connected,online:false).filter(saved.contains)
        return listed + saved.subtracting(listed).sorted()
    }
    func label(_ uid: String) -> String {
        let room=app.mix.rooms.first { $0.id==uid }
        let connected=room.map { app.connected.contains(where:$0.matches) } ?? false
        return (room?.title ?? "Saved output") + (connected ? "" : " (offline)")
    }
    var summary: String {
        guard let saved=level.outputs else { return "Default · selected outputs" }
        return saved.isEmpty ? "No outputs · silent" : choices.filter(saved.contains).map(label).joined(separator:", ")
    }
    var body: some View {
        HStack(alignment:.firstTextBaseline) {
            Menu("Output") {
                Button { level.outputs=nil } label: {
                    Label("Default · selected outputs",systemImage:level.outputs == nil ? "checkmark":"speaker.wave.2")
                }
                Divider()
                ForEach(choices,id:\.self) { uid in
                    Toggle(label(uid),isOn:Binding(get:{ level.outputs?.contains(uid) == true },
                        set:{ value in if value != (level.outputs?.contains(uid) == true) { level.select(uid) } }))
                }
            }.fixedSize()
            Text(summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.accessibilityLabel("Output for "+client.name)
    }
}

struct MixerView: View {
    private var applications: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:compact ? 6:14) {
                if !compact {
                    DisclosureGroup("Routing Matrix",isExpanded:$app.matrixOpen) {
                        RoutingMatrix(app:app).padding(.vertical,8)
                    }
                }
                if app.mix.allAppsTogether == true {
                    Button("Restore per-app routing") { app.groupMode(false) }
                        .disabled(!app.editable)
                } else if app.mix.hasRoutes && !compact {
                    Text("App routes override Default outputs. Unidentified audio stays silent.").font(.caption).foregroundStyle(.secondary)
                }
                if app.apps.isEmpty && app.mix.levels.isEmpty {
                    Text("Play audio in an app to see it here.").font(.callout).foregroundStyle(.secondary)
                } else if !compact {
                    Text("Default follows Outputs. Choose individual destinations to override it.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(app.clients) { client in
                    let binding = Binding<AppLevel>(get:{ app.mix.levels[client.id] ?? AppLevel() },
                                                    set:{ value in
                        var updated=value
                        updated.name=client.name
                        var next=app.mix
                        next.setApp(client.id,updated)
                        if app.compatible(next) { app.mix=next }
                    })
                    VStack(alignment:.leading,spacing:compact ? 3:8) {
                        HStack {
                            let pinned=app.library.favorites[client.id] != nil
                            Button { app.favorite(client) } label: {
                                Image(systemName:pinned ? "star.fill":"star")
                            }.buttonStyle(.plain).help(pinned ? "Unpin favorite and remove shortcut":"Add favorite")
                            Text(client.name).font(.headline).lineLimit(1).help(client.id)
                            Spacer()
                            if client.processes.isEmpty { Text("Closed").font(.caption).foregroundStyle(.secondary) }
                            Button("Reset") { binding.wrappedValue=AppLevel() }
                                .buttonStyle(.link).disabled(app.busy || binding.wrappedValue == AppLevel())
                        }
                        Level(volume:binding.volume,muted:binding.muted,label:client.name)
                        if let peak=app.inputPeak(client.id), !client.processes.isEmpty {
                            SignalMeter(name:"Input · before app volume",peak:peak,barOnly:compact)
                        } else if !client.processes.isEmpty {
                            Text(app.requested ? "Waiting for app input…" : "Start Sync to see this app’s level.")
                                .foregroundStyle(.secondary).font(.caption)
                        }
                        AppTools(app:app,client:client,level:binding)
                        if app.mix.locks[client.id] == nil {
                            if app.mix.allAppsTogether == true {
                                Text("Output · Selected group").font(.caption).foregroundStyle(.secondary)
                            } else {
                                OutputChooser(app:app,level:binding,client:client).disabled(!app.editable)
                            }
                        }
                        if !compact && app.library.favorites[client.id] != nil {
                            HStack { Text("Mute").font(.caption); ShortcutMenu(app:app,action:.mute(client.id)) }
                        }
                    }.padding(compact ? 7:12).background(.background.opacity(0.57),in:RoundedRectangle(cornerRadius:compact ? 9:14))
                }
                if !app.mix.levels.isEmpty {
                    Button("Reset all app levels") {
                        var next=app.mix
                        for (key,var value) in next.levels {
                            value.volume=1
                            value.muted=false
                            next.setApp(key,value)
                        }
                        app.mix=next
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }

    @ObservedObject var app: Controller
    let command: (MixerCommand) -> Void
    var expand: (() -> Void)? = nil
    private var compact: Bool { expand != nil }
    private var settings: some View {
        Menu {
            ForEach(MixerCommand.allCases,id:\.self) { action in
                if action.startsSection { Divider() }
                if action == .monitor {
                    Toggle(action.rawValue,isOn:Binding(get:{ app.monitorEnabled },set:{ _ in command(.monitor) }))
                } else if action == .login {
                    Toggle(action.rawValue,isOn:Binding(get:{ app.loginRequested },set:{ _ in command(.login) }))
                } else if action == .quit {
                    Button(action.rawValue) { command(action) }.keyboardShortcut("q")
                } else {
                    Button(action.rawValue) { command(action) }
                }
            }
        } label: { Image(systemName:"ellipsis.circle").font(compact ? .body:.title2) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Settings and help").accessibilityLabel("Settings and help")
    }
    private var syncButton: some View {
        Button { app.toggle() } label: {
            Label(app.requested ? "Stop Sync":(app.mix.hasRoutes ? "Start App Mix":"Start Sync"),
                  systemImage:app.requested ? "stop.fill":"play.fill")
                .fontWeight(.semibold).lineLimit(1)
        }.buttonStyle(.borderedProminent).tint(app.requested ? Color.red:Color(red:0,green:0.43,blue:0.41))
            .controlSize(compact ? .small:.large)
            .disabled(!app.requested && (app.editingOutput || (app.active.isEmpty && !app.mix.hasRoutes) || app.testing != nil))
    }
    private var trayHeader: some View {
        HStack(spacing:6) {
            Circle().fill(app.engine == nil ? Color.secondary:sea).frame(width:6,height:6)
            Text("HMH AudioSync").font(.system(size:13,weight:.semibold,design:.rounded))
                .lineLimit(1).help(app.status).accessibilityValue(app.status)
            Spacer(minLength:0)
            if !app.wizard && ((app.tab != "Guide" && app.tab != "Scenes") || app.requested) { syncButton }
            if let expand {
                SmallButton("arrow.up.left.and.arrow.down.right","Expand to Full Screen",action:expand)
            }
            settings
        }
    }
    private var header: some View {
        HStack(spacing:10) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:46,height:46)
            VStack(alignment:.leading,spacing:3) {
                Text("HMH AudioSync "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.system(size:17,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing:6) {
                    Circle().fill(app.engine == nil ? Color.secondary:sea).frame(width:7,height:7)
                    Text(app.status).lineLimit(1)
                    if let e=app.engine { Text("·  \(e.mode)").lineLimit(1) }
                }.font(.system(size:12)).foregroundStyle(.secondary)
            }
            Spacer()
            if app.tab != "Guide" && app.tab != "Scenes" {
                Button("বাংলা গাইড") { app.tab="Guide" }.buttonStyle(.link)
            } else if app.requested {
                Button("Stop Sync") { app.stop() }.tint(.red)
            }
            settings
        }
    }
    private var master: some View {
        VStack(spacing:10) {
            HStack {
                Text("Master").font(.system(size:15,weight:.semibold))
                if app.masterLinked {
                    Image(systemName:"link").foregroundStyle(sea).help("Mac volume linked")
                        .accessibilityLabel("Mac volume linked")
                }
                SceneMenu(app:app).controlSize(.small)
                Spacer()
                syncButton
            }
            Level(volume:$app.mix.master,muted:$app.mix.muted,label:"all speakers")
                .controlSize(.large)
            if app.mix.hasSavedRoutes && app.mix.locks.isEmpty {
                HStack {
                    if app.mix.hasRoutes {
                        Text(app.limitedApps.isEmpty ? "App routes" : app.limitedApps.joined(separator:", ")+" · আলাদা রুট")
                            .foregroundStyle(.orange).lineLimit(1)
                        Spacer()
                        Button("Use all checked outputs") { app.groupMode(true) }
                            .disabled(app.busy || app.checkedOutputs.isEmpty)
                    } else {
                        Text("All apps → \(app.checkedOutputs.count) checked outputs").fontWeight(.semibold)
                        Spacer()
                        Text("App routes paused").foregroundStyle(.secondary)
                    }
                }.font(.callout)
            }
        }.padding(15)
            .background(LinearGradient(colors:[sea.opacity(0.15),sea.opacity(0.045)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
    }
    private var messages: some View {
        VStack(alignment:.leading,spacing:6) {
            if let error=app.error {
                HStack {
                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                    Spacer()
                    SmallButton("xmark","Dismiss error") { app.error=nil }
                }
            } else if (!compact && !app.requested) || (app.requested && (app.quiet || app.stalled || !app.silentChecked.isEmpty)) {
                Text(app.advice).foregroundStyle(.secondary)
            } else if let text=app.appMessage {
                Text(text).foregroundStyle(.orange)
            } else if let message=app.notice {
                HStack {
                    Text(message)
                    Spacer()
                    SmallButton("xmark","Dismiss") { app.notice=nil }
                }
            } else if app.active.isEmpty && !app.connected.isEmpty && !app.mix.hasRoutes {
                Text("Select one or more outputs, then start sync.").foregroundStyle(.secondary)
            }
        }.font(.callout).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var defaultCount: Int { app.connected.filter { app.mix.defaultIDs.contains($0.uid) }.count }
    private var picker: some View {
        HStack {
            Text("Online").font(.system(size:compact ? 12:16,weight:.semibold))
            Text("\(defaultCount) of \(app.connected.count)").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if !app.connected.isEmpty {
                let physical=Set(app.connected.filter { $0.kind != .virtual && $0.kind != .aggregate }.map(\.uid))
                let select = !physical.isSubset(of:app.mix.defaultIDs)
                Button(select ? "Select speakers":"Clear") {
                    let ids = Set(app.connected.map(\.uid))
                    var mix=app.mix
                    for i in mix.rooms.indices where ids.contains(mix.rooms[i].id) {
                        mix.rooms[i].selected=select && physical.contains(mix.rooms[i].id)
                    }
                    if app.compatible(mix) { app.mix=mix }
                }.buttonStyle(.link).disabled(app.busy)
            }
            SmallButton("arrow.clockwise","Refresh Mac outputs") { app.refresh() }.disabled(app.busy)
            SmallButton("plus","Connect Bluetooth speaker") { openSettings("com.apple.BluetoothSettings") }
        }
    }
    private var footer: some View {
        VStack(spacing:compact ? 4:10) {
            HStack(spacing:10) {
                Button { app.beginWizard() } label: {
                    Label("Auto Calibrate",systemImage:"mic").frame(maxWidth:.infinity)
                }.disabled(app.engine == nil || app.testing != nil || app.active.count < 2 || app.solo != nil)
                Button { app.rebuild(forceCapture:true) } label: {
                    Label("Re-Sync",systemImage:"arrow.triangle.2.circlepath").frame(maxWidth:.infinity)
                }.disabled(!app.requested || app.busy || app.active.isEmpty)
            }.buttonStyle(.bordered).controlSize(compact ? .small:.large)
            if let e=app.engine {
                HStack {
                    Text(String(format:"System audio  ·  %.1f kHz",e.rate/1000))
                    Spacer()
                    Button("Test together") { e.ping(-2,when:ASClock()+0.20,count:1,delayed:true) }.buttonStyle(.link)
                        .disabled(app.testing != nil || app.solo != nil || app.monitorEnabled)
                }.font(.caption).foregroundStyle(.secondary)
            } else if !compact {
                Text("Right-click the menu bar waveform for settings.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private let tabs = ["Outputs","Apps","Sound","Live","Mac"]
    private var tabPicker: some View {
        Picker("Mixer",selection:$app.tab) {
            ForEach(tabs,id:\.self) { tab in Text(tab).tag(tab) }
        }.pickerStyle(.segmented).labelsHidden()
    }
    @ViewBuilder private var currentPage: some View {
        if app.tab == "Apps" { applications }
        else if app.tab == "Sound" { SoundView(app:app) }
        else if app.tab == "Live" { LiveView(app:app) }
        else if app.tab == "Mac" { MacOutputView(app:app) }
        else { outputList }
    }
    @ViewBuilder private var statusArea: some View {
        if let solo=app.solo {
            Button("End solo · "+app.soloName(solo)) { app.solo=nil }.lineLimit(1).disabled(app.busy)
        }
        if app.pendingGroup {
            VStack(alignment:.leading,spacing:4) {
                Text("Private অ্যাপ শুধু লক করা হেডসেটে থাকবে। অন্য সব অ্যাপ গ্রুপে পাঠাবেন?").font(.caption)
                HStack {
                    Button("Cancel") { app.pendingGroup=false }
                    Button("Use group") { app.groupMode(true,confirmed:true) }.disabled(!app.editable)
                }
            }
        }
        if app.systemOutput == .selected || app.nativeSelected {
            Button(compact ? "Stop Sync-এর আগে Mac Output বদলান" :
                    "Mac → HMH AudioSync · Stop Sync-এর আগে Mac Output বদলান") {
                command(.sound)
            }.buttonStyle(.link).font(compact ? .caption:.callout)
        }
        if compact {
            if app.error != nil || app.appMessage != nil || app.notice != nil ||
                (app.requested && (app.quiet || app.stalled || !app.silentChecked.isEmpty) && app.tab != "Live") {
                messages.lineLimit(2).help(app.error ?? app.appMessage ?? app.notice ?? app.advice)
            }
        } else if app.tab != "Live" && app.tab != "Mac" { messages }
    }
    private var wideMixer: some View {
        HStack(alignment:.top,spacing:28) {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    master
                    statusArea
                    ForEach(tabs,id:\.self) { tab in
                        Button { app.tab=tab } label: {
                            HStack {
                                Text(tab).font(.system(size:16,weight:.medium))
                                Spacer()
                                if tab == app.tab { Image(systemName:"chevron.right").foregroundStyle(sea) }
                            }.padding(11).contentShape(Rectangle())
                                .background(tab == app.tab ? sea.opacity(0.14):Color.clear,
                                            in:RoundedRectangle(cornerRadius:10))
                        }.buttonStyle(.plain).accessibilityAddTraits(tab == app.tab ? .isSelected:[])
                    }
                    if app.engine != nil && app.tab != "Live" {
                        Divider()
                        SignalMeter(name:"Input",peak:app.signals.strongest)
                        SignalMeter(name:"Mix",peak:app.signals.mix)
                    }
                }
            }.frame(width:380)
            Divider()
            VStack(alignment:.leading,spacing:18) {
                Text(app.tab).font(.largeTitle.bold())
                currentPage
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.controlSize(.large)
    }
    private var stackedMixer: some View {
        VStack(spacing:compact ? 6:12) {
            if compact {
                HStack(spacing:4) {
                    SceneMenu(app:app)
                    Text("Master").font(.caption.weight(.medium))
                    if app.masterLinked {
                        Image(systemName:"link").foregroundStyle(sea).accessibilityLabel("Mac volume linked")
                    }
                    Level(volume:$app.mix.master,muted:$app.mix.muted,label:"all speakers")
                }
            } else { master }
            statusArea
            tabPicker
            currentPage
        }
    }
    var body: some View {
        GeometryReader { bounds in
            let wide = !compact && bounds.size.width >= 940
            VStack(spacing:compact ? 6:(wide ? 24:12)) {
                if compact { trayHeader } else { header }
                if !app.pairRequests.isEmpty && app.tab != "Mac" && !app.wizard {
                    Button { app.tab="Mac" } label: {
                        Label("Review Android request · "+String(app.pairRequests.count),systemImage:"iphone")
                    }.tint(.orange).controlSize(.small)
                }
                if app.monitorEnabled && app.tab != "Outputs" {
                    Button { app.stopMonitor() } label: {
                        Label("Input Monitor · Off",systemImage:"mic.slash.fill")
                    }.tint(.orange).controlSize(.small)
                }
                if app.wizard {
                    ScrollView { CalibrationView(app:app) }.frame(maxWidth:760)
                } else if app.tab=="Scenes" {
                    SceneManager(app:app).frame(maxWidth:760)
                } else if app.tab=="Guide" {
                    GuideView(app:app).frame(maxWidth:760)
                } else if wide {
                    wideMixer
                } else {
                    stackedMixer
                }
            }
            .controlSize(compact ? .small:.regular)
            .padding(compact ? 10:(wide ? 30:16))
            .frame(maxWidth:1240,maxHeight:.infinity,alignment:.top)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(.regularMaterial).tint(sea)
    }
    private func rows(online: Bool) -> some View {
        ForEach(app.mix.roomIDs(app.connected,online:online),id:\.self) { key in
            if let original=app.mix.rooms.first(where: { $0.id == key }) {
                RoomRow(app:app,room:Binding(get:{ app.mix.rooms.first { $0.id == key } ?? original },set:{ value in
                    if let index=app.mix.rooms.firstIndex(where: { $0.id == key }) {
                        app.mix.rooms[index]=value
                    }
                }),tray:compact)
            }
        }
    }
    private var outputList: some View {
        VStack(spacing:compact ? 4:8) {
            InputMonitorControls(app:app)
            if app.mix.hasSavedRoutes || !app.mix.locks.isEmpty {
                Picker("Playback",selection:Binding(get:{ app.mix.allAppsTogether == true },set:{ app.groupMode($0) })) {
                    Text("All apps").tag(true)
                    Text("App routes").tag(false)
                }.pickerStyle(.segmented).disabled(app.busy)
                if !compact {
                    Text(app.mix.allAppsTogether != true ? "টিক দেওয়া সব ডিভাইসে একসঙ্গে শুনতে All apps বাছুন।" :
                         "সব অ্যাপ টিক দেওয়া গ্রুপে বাজবে। আগের রুট সেভ আছে।")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if !app.mix.locks.isEmpty {
                Label("Private · locked apps stay on headphones",systemImage:"lock.fill").font(.caption)
            }
            picker
            ScrollView {
                VStack(spacing:compact ? 4:6) {
                    rows(online:true)
                    ForEach(app.informationOnly) { device in
                        HStack {
                            Image(systemName:"info.circle")
                            Text(device.name).lineLimit(1)
                            Spacer()
                            Text(device.uid == SystemOutput.nativeUID ? "Native · Mac" : device.uid == SystemOutput.uid ? "Legacy · Mac" : "Unavailable")
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(compact ? 5:10).background(.background.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
                    }
                    if app.connected.isEmpty {
                        Text("No playable outputs online").foregroundStyle(.secondary)
                    }
                    Button("Open Mac Sound Settings…") { openSettings("com.apple.Sound-Settings.extension") }.buttonStyle(.link)
                    let offline=app.mix.roomIDs(app.connected,online:false)
                    if !offline.isEmpty {
                        HStack {
                            Text("Offline · \(offline.count)").font(.headline)
                            Spacer()
                            Text("Saved outputs").font(.caption).foregroundStyle(.secondary)
                        }.padding(.top,8)
                        rows(online:false)
                    }
                }.padding(.horizontal,1)
            }.scrollBounceBehavior(.basedOnSize)
            footer
        }
    }
}

func openSettings(_ name:String) {
    if let url=URL(string:"x-apple.systempreferences:"+name) { NSWorkspace.shared.open(url) }
}

private struct CalibrationView: View {
    @Environment(\.controlSize) private var size
    @ObservedObject var app: Controller
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"waveform.badge.mic").font(.title).foregroundStyle(sea)
                Text(app.verifying ? "Verify timing":"Calibrate rooms").font(.title2.bold())
                Spacer()
                Text("\(app.readings.count) / \(app.active.count)").monospacedDigit()
            }
            ProgressView(value:Double(app.readings.count),total:Double(max(1,app.active.count))).tint(sea)
            Text("Pause your media. Use the same mic in each room, at the listening position. Turn off noise reduction. Three short tones will play. Audio stays in memory only.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let mic=app.mic {
                Picker("Microphone",selection:Binding(get:{mic.uid},set:{app.mix.micUID=$0})) {
                    ForEach(app.microphones) { Text($0.name).tag($0.uid) }
                }.disabled(app.recording || !app.readings.isEmpty || app.verifying)
            } else {
                Label("Connect BY-V20 or a USB mic.",systemImage:"mic.slash").foregroundStyle(.orange)
            }
            ForEach(app.active) { d in
                HStack {
                    Image(systemName: app.readings[d.uid] != nil ? "checkmark.circle.fill":(app.next?.uid==d.uid ? "circle.inset.filled":"circle"))
                        .foregroundStyle(sea)
                    Text(app.title(d.uid)).lineLimit(1)
                    Spacer()
                    if let r=app.readings[d.uid] {
                        Text(String(format:"%.1f ms  ·  spread %.1f",r.ms,r.spread)).monospacedDigit()
                    } else if app.next?.uid==d.uid { Text("Next").foregroundStyle(sea) }
                }
            }
            if app.recording {
                HStack { ProgressView().controlSize(.small); Text(app.progress) }
            } else if app.next != nil {
                Picker("Walk time",selection:$app.countdown) {
                    Text("Now").tag(0); Text("15s").tag(15); Text("30s").tag(30); Text("60s").tag(60)
                }.pickerStyle(.segmented)
            }
            if let error=app.calError { Text(error).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true) }
            if app.verifying {
                if let gap=app.verification {
                    Text(String(format:"Measured difference · %.1f ms",gap)).font(.headline)
                    Text(gap <= 10 ? "Within the 10 ms target.":"Above target. Adjust room delay manually or recalibrate.").font(.callout)
                } else {
                    Text("Delays saved. Repeat the walk to measure the difference after correction.").font(.callout)
                }
            }
            HStack {
                Button(app.verifying && !app.recording ? "Done":"Cancel") { app.endWizard() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if let next=app.next {
                    Button("Measure " + app.title(next.uid)) { app.collect(countdown:app.countdown) }
                        .disabled(app.recording || app.mic == nil).buttonStyle(.borderedProminent)
                } else if !app.verifying {
                    Button("Apply delays") { app.applyCalibration() }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(size == .small ? 4:12).frame(maxWidth:.infinity).fixedSize(horizontal:false,vertical:true)
    }
}

private struct MacOutputView: View {
    @ObservedObject var app: Controller
    @Environment(\.controlSize) private var size
    private var compact: Bool { size == .small }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:compact ? 7:13) {
                PhonesControl(app:app)
                Divider()
                LoginControl(app:app)
                Divider()
                if !compact { Label("HMH AudioSync",systemImage:"desktopcomputer").font(.title2.bold()) }
                Text(app.masterIssue ? "Mac controls unavailable" : app.masterLinked ? "Mac volume linked" :
                    app.nativeAvailable ? "Native driver available" : app.editingOutput ? "Updating…" : app.systemOutput.label)
                    .font(.headline).foregroundStyle(sea)
                if app.nativeAvailable || app.nativeSelected {
                    Text("Native ডিভাইস বাছলে Mac-এর বর্তমান ভলিউম ও মিউট মাস্টারে আসবে। এরপর কিবোর্ড, Sound বা অ্যাপ থেকে বদলাতে পারবেন।")
                    if app.systemOutput == .ready || app.systemOutput == .selected {
                        Text("একই নামে দুটি আউটপুট আছে। ভলিউম স্লাইডার সক্রিয় আছে এমনটি বাছুন। Remove Mac Output শুধু পুরোনো ডিভাইস সরায়।").foregroundStyle(.orange)
                    }
                } else {
                    Text("Native driver পাওয়া যায়নি। পুরোনো আউটপুটে শুধু অ্যাপের Master volume কাজ করে।")
                }
                if let error=app.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                if !app.nativeAvailable && app.systemOutput == .available {
                    Button("Add HMH AudioSync to Sound") { app.editOutput(add:true) }
                        .buttonStyle(.borderedProminent).disabled(app.requested || app.editingOutput)
                    Text("Stop Sync করে এই Mac-এর BlackHole 2ch দিয়ে আউটপুট যোগ করুন।")
                }
                if !app.nativeAvailable && (app.systemOutput == .missing || app.systemOutput == .offline || app.systemOutput == .conflict) {
                    Text("BlackHole 2ch ও Audio MIDI Setup পরীক্ষা করুন। অন্য ডিভাইস বেছে রেখেও Start Sync ব্যবহার করতে পারবেন।")
                }
                if compact {
                    Text("Start Sync চালিয়ে Sound → Output থেকে HMH AudioSync বাছুন।")
                } else {
                    Text("১। Outputs থেকে স্পিকার বেছে Start Sync চাপুন।")
                    Text("২। চাইলে Sound → Output থেকে HMH AudioSync বাছুন। Apps থেকে প্রতিটি অ্যাপের গন্তব্য ঠিক করুন।")
                }
                Button("Open Mac Sound Settings…") { openSettings("com.apple.Sound-Settings.extension") }
                Text("Stop Sync বা Quit করার আগে Sound থেকে আগের স্পিকারটি আবার বাছুন। সিঙ্ক বন্ধ থাকলে এই ভার্চুয়াল আউটপুটে কিছু শোনা যাবে না।")
                Divider()
                Text("Native ডিভাইসে BlackHole লাগে না। পুরোনো আউটপুট BlackHole 2ch ব্যবহার করে। অন্য রেকর্ডিং অ্যাপে ওই ইনপুট বাছলে সেটি অডিও পেতে পারে। AudioSync নিজে Mac-এর ডিফল্ট বদলায় না।")
                    .font(.callout).foregroundStyle(.secondary)
                if app.systemOutput == .ready {
                    if app.confirmRemoval {
                        Text("শুধু HMH AudioSync আউটপুটটি Mac থেকে সরাবেন?")
                        HStack {
                            Button("Cancel") { app.confirmRemoval=false }
                            Button("Remove",role:.destructive) { app.confirmRemoval=false; app.editOutput(add:false) }
                                .disabled(app.requested || app.editingOutput)
                        }
                    } else {
                        Button("Remove Mac Output…") { app.confirmRemoval=true }.disabled(app.requested || app.editingOutput)
                    }
                }
            }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                .font(compact ? .callout:.body).padding(compact ? 7:14).background(.background.opacity(0.6),in:RoundedRectangle(cornerRadius:14))
        }
    }
}
