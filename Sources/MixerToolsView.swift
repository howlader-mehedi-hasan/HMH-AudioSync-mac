import SwiftUI
import ServiceManagement

struct PhonesControl: View {
    @ObservedObject var app:Controller
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle("Android · HMH Audio Receive",isOn:Binding(get:{app.phoneServer != nil},set:{
                app.sharePhones($0)
            })).toggleStyle(.checkbox).font(.headline)
            if let server=app.phoneServer {
                Text(app.phoneState).textSelection(.enabled)
                ForEach(app.pairRequests) { request in
                    VStack(alignment:.leading,spacing:5) {
                        Label(request.name,systemImage:"iphone").lineLimit(1)
                        Text(request.digits).font(.system(.title2,design:.monospaced).bold())
                        Text("ফোনে একই সংখ্যা দেখলেই Allow চাপুন।")
                        HStack {
                            Button("Decline") {server.respond(request.id,allow:false)}
                            Button("Allow") {server.respond(request.id,allow:true)}.buttonStyle(.borderedProminent)
                        }
                    }.padding(9).background(.orange.opacity(0.14),in:RoundedRectangle(cornerRadius:10))
                }
                Text("Connected · "+String(app.phones.count)).font(.headline)
                ForEach(app.trustedPhones) { phone in
                    HStack {
                        Image(systemName:app.phones.contains(where:{$0.uid==phone.uid}) ? "checkmark.circle.fill":"iphone")
                        Text(phone.name).lineLimit(1)
                        Spacer()
                        Button("Forget") { server.forget(phone) }.controlSize(.small)
                    }
                }
                Text("একই Wi-Fi-তে ফোনে Audio Receive খুলে এই Mac-এর নাম চাপুন। প্রথমবার এখানে অনুমোদন দিন। Outputs থেকে ফোন বেছে Start Sync চাপুন।")
                Text("Input Monitor চালালে টিক দেওয়া ফোনেও মাইকের শব্দ যাবে।").foregroundStyle(.orange)
                Button("Go to Outputs") { app.tab="Outputs" }
            } else {
                if !app.phoneState.isEmpty { Text(app.phoneState).foregroundStyle(.orange) }
                Text("নিজের Wi-Fi-তে Android ফোনকে আলাদা স্পিকার হিসেবে যোগ করুন।").foregroundStyle(.secondary)
            }
        }.font(.callout).fixedSize(horizontal:false,vertical:true)
    }
}

struct LoginControl: View {
    @ObservedObject var app: Controller
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle("Open at Login",isOn:Binding(get:{ app.loginRequested },set:{ app.setLogin($0) }))
                .toggleStyle(.checkbox)
            if let reason=app.loginError { Text(reason).foregroundStyle(.red) }
            if app.loginStatus == .requiresApproval {
                Text("অনুরোধ করা হয়েছে। Login Items থেকে HMH AudioSync অনুমোদন করুন।").foregroundStyle(.orange)
            } else if app.loginStatus == .enabled {
                Text("লগইনে অ্যাপ খুলবে। প্রতিবার অ্যাপ চালু হলে সেভ করা আউটপুটে সিঙ্ক নিজে থেকেই শুরু হবে।").foregroundStyle(.secondary)
            } else {
                Text("লগইনে অ্যাপ খুলবে না। নিজে অ্যাপ খুললে Start Sync চাপুন।").foregroundStyle(.secondary)
            }
            Button("Open Login Items…") { app.openLoginSettings() }.buttonStyle(.link)
        }.font(.callout).onAppear { app.refreshLogin() }
    }
}

struct ShortcutMenu: View {
    @ObservedObject var app: Controller
    let action: MixerShortcut
    var slot:Int? { app.library.shortcuts.first(where:{ $0.value==action })?.key }
    var body: some View {
        HStack {
            Menu(slot.map { "⌃⌥⌘\($0)" } ?? "Shortcut") {
                Button("None") { app.assign(nil,to:action) }
                ForEach(1...9,id:\.self) { key in
                    Button("⌃⌥⌘\(key)") { app.assign(key,to:action) }
                        .disabled(app.library.shortcuts[key] != nil && slot != key)
                }
            }.fixedSize().controlSize(.small)
            if let slot, app.unavailableSlots.contains(slot) {
                Text("Unavailable").foregroundStyle(.orange).font(.caption)
            }
        }
    }
}

struct SceneMenu: View {
    @ObservedObject var app: Controller
    var body: some View {
        Menu {
            ForEach(app.library.scenes) { scene in
                Button(scene.name) { app.recall(scene) }
            }
            if let undo=app.undoScene {
                Button("Undo scene change") { app.recall(MixerScene(name:"Undo",mix:undo),undo:true) }
            }
            Divider()
            Button("Save & manage scenes…") { app.tab="Scenes" }
        } label: {
            Label("Scenes",systemImage:"square.stack.3d.up")
        }.disabled(!app.editable).fixedSize().help("Scenes · recall or save a setup")
    }
}

struct SceneManager: View {
    @ObservedObject var app: Controller
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Scenes").font(.headline)
                Spacer()
                Button("Back to mixer") { app.tab="Outputs" }
            }
            Text("আউটপুট, ভলিউমের অনুপাত, মিউট, ম্যানুয়াল ডিলে, অ্যাপ রুট ও EQ সেভ করুন। Master, Private lock ও বর্তমান ক্যালিব্রেশন অপরিবর্তিত থাকবে।").font(.callout)
            HStack {
                TextField("Scene name",text:$app.newSceneName).textFieldStyle(.roundedBorder)
                Button("Save") {
                    let before=app.library.scenes.count
                    app.saveScene(app.newSceneName)
                    if app.library.scenes.count>before { app.newSceneName="" }
                }.disabled(app.newSceneName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !app.editable)
            }
            if let error=app.error {
                Button(error+"  ×") { app.error=nil }.buttonStyle(.plain).foregroundStyle(.red)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    ForEach(app.library.scenes) { scene in
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Text(scene.name).fontWeight(.semibold).lineLimit(1)
                                Spacer()
                                Button("Use") { app.recall(scene) }.disabled(!app.editable)
                                ShortcutMenu(app:app,action:.scene(scene.id))
                            }
                            let next=scene.restored(over:app.mix)
                            let ids=next.inputMix.levels.values.reduce(into:next.defaultIDs) { $0.formUnion($1.outputs ?? []) }
                            let rooms=next.rooms.filter { ids.contains($0.id) }
                            Text(rooms.isEmpty ? "No destinations" : rooms.map { room in
                                room.title+(app.connected.contains(where:room.matches) ? "" : " (offline)")
                            }.joined(separator:", ")).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                if app.deletingScene==scene.id {
                                    Button("Cancel") { app.deletingScene=nil }
                                    Button("Confirm delete",role:.destructive) { app.removeScene(scene.id); app.deletingScene=nil }
                                } else {
                                    Button("Update from mixer") {
                                        if let i=app.library.scenes.firstIndex(where:{ $0.id==scene.id }) {
                                            app.library.scenes[i].snapshot=app.mix
                                        }
                                    }.disabled(!app.editable)
                                    Button("Delete…") { app.deletingScene=scene.id }
                                }
                            }.buttonStyle(.link)
                        }.padding(10).background(.background.opacity(0.6),in:RoundedRectangle(cornerRadius:10))
                    }
                    Text("Favorites · Mute shortcuts").font(.headline)
                    if app.library.favorites.isEmpty { Text("Apps ট্যাবে তারকা চিহ্নে চাপুন।") }
                    ForEach(app.clients.filter { app.library.favorites[$0.id] != nil }) { client in
                        HStack {
                            Text(client.name)
                            Spacer()
                            ShortcutMenu(app:app,action:.mute(client.id))
                        }
                    }
                    Text("Control + Option + Command + 1–9 · মিক্সার চললে অন্য অ্যাপ থেকেও কাজ করবে।").font(.caption)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
}

struct SoloButton: View {
    @ObservedObject var app:Controller
    let target:SoloTarget
    var body: some View {
        Button(app.solo==target ? "End solo":"Solo") {
            app.solo=app.solo==target ? nil:target
        }.controlSize(.small).disabled(!app.editable)
            .help("Listen only to "+app.soloName(target))
    }
}

struct AppTools: View {
    @ObservedObject var app:Controller
    let client:AudioApp
    @Binding var level:AppLevel
    private var headphones:[Endpoint] { app.connected.filter(\.supportsHeadphones) }
    var body: some View {
        HStack {
            SoloButton(app:app,target:.app(client.id))
            Menu {
                Text("Auto Duck · same outputs only")
                Button("Off") { level.duck=nil }
                ForEach(DuckRole.allCases,id:\.self) { role in
                    Button(role.rawValue) { level.duck=role }
                }
            } label: {
                Text(level.duck?.rawValue ?? "Auto Duck")
            }.fixedSize().help("Priority audio lowers music on shared outputs")
            Menu {
                if app.mix.locks[client.id] != nil {
                    Button("Unlock · keep headset route") { app.pin(client,to:nil) }
                }
                Text("Choose your own headphones")
                if headphones.isEmpty { Text("No compatible device online") }
                ForEach(headphones) { d in
                    Button(app.title(d.uid)) { app.pin(client,to:d.uid) }
                }
            } label: {
                Label("Private",systemImage:app.mix.locks[client.id] == nil ? "lock.open":"lock.fill")
            }.fixedSize()
        }.disabled(!app.editable).controlSize(.small)
        if let id=app.mix.locks[client.id] {
            Text("Private → "+app.title(id)+(headphones.contains(where:{$0.uid==id}) ? "" : " · Offline / silent"))
                .font(.caption).foregroundStyle(.orange)
        }
    }
}

struct RoutingMatrix: View {
    @ObservedObject var app: Controller
    private var ids:[String] {
        app.mix.roomIDs(app.connected,online:true)+app.mix.roomIDs(app.connected,online:false)
    }
    private func cell(_ client:AudioApp,_ uid:String) -> some View {
        let selected=(app.mix.inputMix.levels[client.id]?.outputs ?? app.mix.defaultIDs).contains(uid)
        let online=app.connected.contains { $0.uid==uid }
        let signal=online && app.signals.contributions[client.id]?.contains(uid)==true
        let locked=app.mix.locks[client.id] != nil
        return Button {
            app.changeRoute(client,device:uid)
        } label: {
            HStack(spacing:6) {
                Image(systemName:selected ? (online ? "checkmark.square.fill":"clock"):"square")
                Circle().fill(selected && signal ? Color.accentColor:Color.secondary.opacity(0.2))
                    .frame(width:7,height:7)
            }.frame(width:98,height:30)
                .background(selected ? Color.accentColor.opacity(0.12):Color.secondary.opacity(0.06),
                            in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain).disabled(locked || !app.editable || (!online && !selected) || app.mix.allAppsTogether==true)
            .accessibilityLabel(client.name+" → "+app.title(uid))
            .accessibilityValue(selected ? (signal ? "Assigned with signal":"Assigned"):"Not assigned")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("টিক মানে নির্বাচিত। সবুজ বিন্দু মানে অ্যাপের সিগন্যাল মিক্সে এসেছে, Master ও স্পিকারের ভলিউম প্রয়োগের আগে।").font(.caption)
            if app.mix.allAppsTogether==true {
                Button("Enable App routes to edit") { app.groupMode(false) }.disabled(!app.editable)
            }
            if let edit=app.lastRoute, app.canUndoRoute {
                Button("Undo · "+edit.client.name) { app.undoRoute() }.buttonStyle(.link)
            }
            if app.clients.isEmpty { Text("Play audio in an app to add a row.") }
            if ids.isEmpty { Text("Connect a speaker in Outputs.") }
            let rows=app.clients
            let outputs=ids
            HStack(alignment:.top,spacing:6) {
                VStack(alignment:.leading,spacing:5) {
                    Text("Apps").frame(height:52)
                    ForEach(rows) { client in
                        VStack(alignment:.leading,spacing:2) {
                            Text(client.name).lineLimit(1).help(client.name)
                            if app.mix.locks[client.id] != nil {
                                Label("Private",systemImage:"lock.fill").font(.caption)
                            } else {
                                Button(app.mix.levels[client.id]?.outputs == nil ? "Default":"Use default") {
                                    app.changeRoute(client,device:nil)
                                }.font(.caption).buttonStyle(.link)
                                    .disabled(!app.editable || app.mix.allAppsTogether==true || app.mix.levels[client.id]?.outputs == nil)
                            }
                        }.frame(width:120,height:40,alignment:.leading)
                    }
                }
                ScrollView(.horizontal) {
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:5) {
                            ForEach(outputs,id:\.self) { uid in
                                VStack(spacing:2) {
                                    Text(app.title(uid)).lineLimit(2).help(app.title(uid))
                                    Text(app.connected.contains(where:{$0.uid==uid}) ? "Online":"Offline")
                                        .foregroundStyle(.secondary).font(.caption)
                                }.frame(width:98,height:52)
                            }
                        }
                        ForEach(rows) { client in
                            HStack(spacing:5) {
                                ForEach(outputs,id:\.self) { uid in cell(client,uid) }
                            }.frame(height:40)
                        }
                    }.padding(.bottom,9)
                }.scrollIndicators(.visible)
            }
        }
    }
}

struct SyncCheck: View {
    @ObservedObject var app:Controller
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("Sync check").font(.headline)
            if let latest=app.library.measurements.first {
                let old=app.library.measurements.dropFirst().first
                Text(latest.changed(app.active) ? "আউটপুট বদলেছে · আবার মাপুন।":"একই আউটপুট সেট আছে।")
                Text(latest.date.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                if let old {
                    Text("Previous · "+old.date.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                    if let gap=old.verifiedGap { Text(String(format:"Previous gap · %.1f ms",gap)) }
                }
                if let gap=latest.verifiedGap { Text(String(format:"Verified gap · %.1f ms",gap)) }
                if let old, old.mic != latest.mic || old.mic.isEmpty { Text("আগের মাইক আলাদা বা অজানা। মাপ সরাসরি তুলনাযোগ্য নয়।").foregroundStyle(.orange) }
                let ids=Set(latest.values.keys).union(old?.values.keys.map { $0 } ?? []).sorted()
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:4) {
                    GridRow { Text("Output"); Text("Previous"); Text("Latest") }
                    ForEach(ids,id:\.self) { id in
                        GridRow {
                            Text(app.title(id)).lineLimit(1)
                            Text(old?.values[id].map { String(format:"%.1f ms",$0) } ?? "—")
                            Text(latest.values[id].map { String(format:"%.1f ms",$0) } ?? "—")
                        }
                    }
                }.font(.caption).monospacedDigit()
            } else {
                Text("Auto Calibrate → Apply delays দিয়ে মাপ সেভ করুন।")
            }
            Button("Auto Calibrate") { app.beginWizard() }
                .disabled(!app.editable || app.engine == nil || app.active.count<2 || app.solo != nil)
        }
    }
}

struct InputMonitorControls: View {
    @ObservedObject var app:Controller
    private var shortcut: some View {
        Toggle("Input Monitor",isOn:Binding(get:{ app.monitorEnabled },set:app.setMonitor))
            .toggleStyle(.checkbox).fixedSize()
            .disabled(!app.monitorEnabled && (!app.editable || app.chosenInput == nil || app.checkedOutputs.isEmpty))
            .help("Play input through checked outputs. Lower Master first to avoid feedback.")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:6) {
                shortcut
                Picker("Input",selection:Binding(get:{ app.monitorUID },set:app.selectInput)) {
                    Text("Choose input…").tag("")
                    if !app.monitorUID.isEmpty && app.chosenInput == nil { Text("Offline").tag(app.monitorUID) }
                    ForEach(app.monitorInputs,id:\.hardwareUID) { input in
                        Text(input.name).tag(input.hardwareUID)
                    }
                }.labelsHidden().accessibilityLabel("Input device")
                    .help(app.chosenInput?.name ?? "Select an audio input")
            }
            if app.monitorEnabled {
                HStack(spacing:6) {
                    Image(systemName:"mic.fill").foregroundStyle(.orange)
                    Text(app.monitorReady ? "Live":"Opening…").font(.caption)
                    ProgressView(value:Double(min(1,max(0,app.monitorPeak))))
                        .accessibilityLabel("Input level").frame(maxWidth:90)
                    Spacer(minLength:0)
                    Text("→ "+app.checkedOutputs.map { app.title($0.uid) }.joined(separator:", "))
                        .lineLimit(1).font(.caption).help(app.checkedOutputs.map { app.title($0.uid) }.joined(separator:", "))
                }
                HStack(spacing:6) {
                    Text("Gain")
                    Slider(value:$app.monitorDB,in:-30...12,step:1) { Text("Monitor gain") }
                        .labelsHidden().disabled(!app.monitorReady)
                    Text(String(format:"%+.0f dB",app.monitorDB)).monospacedDigit().frame(width:54)
                    Button("Off") { app.stopMonitor() }.tint(.red)
                }.font(.callout)
            } else if app.chosenInput != nil && app.monitorMessage == nil {
                Text(app.checkedOutputs.isEmpty ? "Outputs থেকে স্পিকার বাছুন।" :
                     app.checkedOutputs.contains(where:{$0.phone != nil || $0.kind == .virtual}) ? "সতর্কতা · মাইক ফোন বা ভার্চুয়াল আউটপুটেও যাবে।" :
                     "শিস এড়াতে Master কমিয়ে হেডফোন ব্যবহার করুন।")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let text=app.monitorMessage {
                HStack {
                    Text(text).font(.caption).foregroundStyle(.orange).lineLimit(3).help(text)
                    Spacer()
                    Button("×") { app.monitorMessage=nil }.accessibilityLabel("Dismiss monitor message")
                }
            }
        }.controlSize(.small).padding(6)
            .background(Color.accentColor.opacity(app.monitorEnabled ? 0.14:0.05),in:RoundedRectangle(cornerRadius:8))
    }
}
