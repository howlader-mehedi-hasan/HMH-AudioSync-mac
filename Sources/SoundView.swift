import SwiftUI

private struct Decibels: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        HStack {
            Text(title).frame(width:88,alignment:.leading)
            Slider(value:$value,in:range,step:0.5) { Text(title) }.labelsHidden()
            Text(String(format:"%+.1f dB",value)).monospacedDigit().frame(width:68,alignment:.trailing)
        }.font(.callout)
    }
}

struct ToneView: View {
    @Binding var tone: Tone
    let headphones: Bool
    private let labels = ["31 Hz","63 Hz","125 Hz","250 Hz","500 Hz","1 kHz","2 kHz","4 kHz","8 kHz","16 kHz"]
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Sound processing").font(.headline)
                Spacer()
                Toggle("Bypass",isOn:Binding(get:{ !tone.enabled },set:{ tone.enabled = !$0 }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            HStack {
                ForEach(Profile.allCases,id:\.rawValue) { item in
                    Button(item.rawValue) { tone.apply(item) }
                        .buttonStyle(.bordered).tint(tone.profile == item ? Color.accentColor : Color.secondary)
                }
            }
            Text(tone.enabled ? (tone.profile == .night ? "Night · reduced peaks at −9.9 dBFS" : "Peak limiter active · −0.18 dBFS ceiling") : "Bypassed · turn off Bypass to hear changes.")
                .foregroundStyle(.secondary).font(.caption)
            Decibels(title:"Volume boost",value:$tone.boost,range:0...12)
            Decibels(title:"Bass boost",value:$tone.bass,range:0...12)
            HStack {
                Text("Balance").frame(width:65,alignment:.leading)
                Text("L")
                Slider(value:$tone.balance,in:-1...1,step:0.01) { Text("Left/right balance") }.labelsHidden()
                Text("R")
                Button(tone.balance == 0 ? "Center" : String(format:"%+.0f%%",tone.balance*100)) { tone.balance=0 }
                    .frame(width:68).help("Center balance")
            }.font(.callout)
            if headphones {
                Divider()
                Toggle("Virtual 3D · use this output as headphones",isOn:Binding(get:{ tone.spatial != nil },set:{ on in
                    var next=tone
                    next.spatial=on ? 0.5 : nil
                    if on { next.enabled=true }
                    tone=next
                }))
                if let intensity=tone.spatial {
                    HStack {
                        Text("Intensity")
                        Slider(value:Binding(get:{ tone.spatial ?? 0 },set:{ tone.spatial=$0 }),in:0...1,step:0.01)
                        Text("\(Int((intensity*100).rounded()))%").monospacedDigit()
                    }.disabled(!tone.enabled)
                }
            }
            Divider()
            HStack {
                Text("10-band EQ").font(.headline)
                Spacer()
                Button("Reset sound") { tone=Tone() }.buttonStyle(.link)
            }
            ForEach(labels.indices,id:\.self) { i in
                Decibels(title:labels[i],value:$tone.bands[i],range:-12...12)
            }
        }.padding(14).background(.background.opacity(0.57),in:RoundedRectangle(cornerRadius:14))
    }
}

struct SoundView: View {
    @ObservedObject var app: Controller
    private var selected: Int? { app.mix.rooms.firstIndex { $0.id == app.soundID } }
    private var tone: Binding<Tone> {
        Binding(get: {
            if let i=selected, let saved=app.mix.rooms[i].tone { return saved }
            return app.mix.tone ?? Tone()
        },set:{ value in
            if let i=selected { app.mix.rooms[i].tone=value }
            else { app.mix.tone=value }
        })
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Picker("Edit sound for",selection:$app.soundID) {
                    Text("Default for all outputs").tag("")
                    ForEach(app.mix.rooms) { room in
                        Text(room.title + " · " + (room.kind ?? .bluetooth).rawValue).tag(room.id)
                    }
                }
                if let i=selected {
                    if app.mix.rooms[i].tone == nil {
                        Text("Using default sound. Edits create a separate setting for this output.")
                            .foregroundStyle(.secondary).font(.caption)
                    } else {
                        Button("Use default sound") { app.mix.rooms[i].tone=nil }.buttonStyle(.link)
                    }
                }
                Toggle("Bypass sound on all outputs",isOn:Binding(get:{ app.mix.bypassAll ?? false },set:{ app.mix.bypassAll=$0 }))
                let headphones=app.connected.contains { $0.uid == app.soundID && $0.supportsHeadphones }
                ToneView(tone:tone,headphones:headphones).disabled(app.mix.bypassAll == true)
                if !headphones {
                    Text("For Virtual 3D, choose a connected stereo headphone output (3.5 mm, Bluetooth or USB).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
