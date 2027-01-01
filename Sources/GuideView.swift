import SwiftUI

private struct Lesson {
    let title: String
    let icon: String
    let lines: [String]
    let tab: String
    static let steps = [
        Lesson(title:"প্রথমে আউটপুট বাছুন",icon:"hifispeaker.2",lines:[
            "Outputs → Online থেকে এক বা একাধিক স্পিকারে টিক দিন। নিচে Offline অংশে আগে দেখা ডিভাইস থাকবে। আবার সংযুক্ত হলে উপরে উঠবে।",
            "আগের রুট থাকলে All apps বাছুন। Private লক ছাড়া অন্য অ্যাপগুলো টিক দেওয়া গ্রুপে বাজবে। আলাদা রুট ফিরিয়ে আনতে App routes চাপুন।",
            "Master volume কমিয়ে Start Sync চাপুন। Test দিয়ে একটি ডিভাইস চেনা যায়। HMH AudioSync নিজে মিক্সারের ইনপুট, স্পিকার নয়।"
        ],tab:"Outputs"),
        Lesson(title:"Start Sync ও অনুমতি",icon:"play.circle",lines:[
            "Start Sync চাপুন। macOS অনুমতি চাইলে Allow দিন। এরপর Sync active লেখা দেখুন।",
            "অনুমতি না পেলে … → System Audio Permission… খুলুন। Privacy & Security → Screen & System Audio Recording অথবা System Audio Recording-এ HMH AudioSync চালু করুন।",
            "প্রয়োজনে Quit HMH AudioSync দিয়ে বন্ধ করে আবার খুলুন এবং Start Sync চাপুন। Input Monitor ও Auto Calibrate-এর জন্য Microphone অনুমতি লাগে।"
        ],tab:"Outputs"),
        Lesson(title:"ফোনকে স্পিকার করুন",icon:"iphone",lines:[
            "Mac → Android · HMH Audio Receive চালু করুন। Local Network অনুমতি চাইলে দিন। একই ব্যক্তিগত Wi-Fi-তে ফোনে HMH Audio Receive খুলুন।",
            "Nearby Macs থেকে Mac-এর নাম চাপুন। প্রথমবার দুই স্ক্রিনে একই সংখ্যা দেখলে Mac ট্যাবে Allow চাপুন। কিছু টাইপ করতে হবে না। অচেনা অনুরোধে Decline দিন।",
            "Outputs-এ ফোনে টিক দিয়ে Start Sync চাপুন। Apps থেকেও আলাদা ফোন বাছা যায়। বন্ধ করতে ফোনে Disconnect করুন। অনুমতি সরাতে Mac → Forget চাপুন।"
        ],tab:"Mac"),
        Lesson(title:"ইনপুটের শব্দ সরাসরি শুনুন",icon:"mic",lines:[
            "আগে Master কমিয়ে হেডফোন ব্যবহার করুন। Outputs-এ টিক দেওয়া সব ফোন ও স্পিকারে মাইকের শব্দ যাবে। মাইক স্পিকারের কাছে রাখলে তীব্র শিস উঠতে পারে।",
            "Choose input… থেকে ডিভাইস বেছে Input Monitor-এ টিক দিন। Microphone অনুমতি দিন। শুধু ইনপুট শুনতে Start Sync দরকার নেই। Live হলে ধীরে Gain বাড়ান।",
            "শিস উঠলে সঙ্গে সঙ্গে Off চাপুন। মেনুবারের আইকনে রাইট-ক্লিক করেও Input Monitor বন্ধ করা যায়। ইনপুট বা গ্রুপ বদলালে আবার টিক দিতে হবে।"
        ],tab:"Outputs"),
        Lesson(title:"Mac-এর Sound Output",icon:"desktopcomputer",lines:[
            "Mac ট্যাবে Native driver available দেখলে সিস্টেম ভলিউম সমর্থিত ড্রাইভার শনাক্ত হয়েছে। পুরোনো BlackHole আউটপুটে শুধু অ্যাপের মাস্টার কাজ করে।",
            "গান থামিয়ে Start Sync চাপুন। Open Mac Sound Settings… → Output → HMH AudioSync বাছুন। Mac volume linked দেখলে কিবোর্ড দিয়ে ভলিউম কমিয়ে গান চালান।",
            "সিঙ্ক বন্ধ থাকলে এই আউটপুটে শব্দ শোনা যাবে না। Stop Sync বা Quit করার আগে Mac-এর আগের আউটপুট আবার বাছুন।"
        ],tab:"Mac"),
        Lesson(title:"শব্দ বদলাচ্ছে কি না দেখুন",icon:"waveform",lines:[
            "সাধারণ অডিও ফাইল চালান। Live খুলে Input, Mix ও Output-এর মিটার দেখুন। ফ্রেম বাড়লেও সিগন্যাল নীরব হতে পারে।",
            "Master volume কমান। তারপর একটি ডিভাইসের স্লাইডার বা স্পিকার আইকন দিয়ে শুধু সেটির ভলিউম বা মিউট পরীক্ষা করুন।",
            "মাস্টারের পাশে Mac দেখলে কিবোর্ড, Sound মেনু ও মাস্টার একসঙ্গে বদলায়। প্রতিটি স্পিকারের আলাদা স্লাইডার তার নিজের অনুপাত রাখে।"
        ],tab:"Live"),
        Lesson(title:"এক অ্যাপ, আলাদা আউটপুট",icon:"square.stack.3d.up",lines:[
            "All apps চালু থাকলে আগে App routes বাছুন। Apps → Output → Default নিলে টিক দেওয়া গ্রুপে বাজবে। আলাদা ডিভাইস বাছলে ওই অ্যাপ শুধু সেগুলোতে বাজবে।",
            "Chrome-এ শুধু HDMI আর Spotify-তে দুই M4 বাছুন। স্লাইডারের নিচে Input মিটার মিউটের আগের লেভেল দেখায়। একই ব্রাউজারের ট্যাবগুলো একসঙ্গে নিয়ন্ত্রিত হয়।",
            "সব টিক সরালে No outputs · silent। offline ডিভাইস ফিরলে নিজে থেকে যোগ হবে। Reset করলে ভলিউম ও রুট দুটোই ডিফল্টে ফেরে।"
        ],tab:"Apps"),
        Lesson(title:"EQ ও হেডফোন",icon:"slider.horizontal.3",lines:[
            "Sound → Edit sound for থেকে ঠিক যে ডিভাইসে শুনছেন সেটি বাছুন। Music, Movie, Voice বা Night চাপুন। EQ, Volume boost, Bass boost ও Balance অল্প করে বদলান।",
            "Bypass sound on all outputs বন্ধ রাখুন। নিজের EQ থাকা ডিভাইসে সাধারণ সেটিং ফেরাতে Use default sound চাপুন।",
            "স্টেরিও হেডফোন বেছে Virtual 3D চালু করে Intensity ঠিক করুন। Test বা ক্যালিব্রেশন টোনে EQ প্রযোজ্য নয়।"
        ],tab:"Sound"),
        Lesson(title:"সময় মেলান",icon:"clock",lines:[
            "Outputs → Test together দিয়ে শুনুন। আগে শোনা স্পিকারের স্লাইডার আইকন খুলে Delay বাড়ান। Reset করলে ম্যানুয়াল পরিবর্তন সরে যাবে।",
            "দুই বা বেশি ডিভাইস নিয়ে Auto Calibrate করতে হলে গান থামিয়ে একই মাইক প্রতিটি ঘরে নিয়ে Measure চাপুন।",
            "Apply delays দিয়ে সেভ করুন। Verify timing-এ আবার মেপে দেখুন। নতুন করে সংযোগ খুলতে Re-Sync ব্যবহার করুন।"
        ],tab:"Outputs"),
        Lesson(title:"শব্দ নেই বা বদলাচ্ছে না",icon:"stethoscope",lines:[
            "Live-এ Input নীরব হলে সাধারণ ফাইল চালিয়ে অনুমতি দেখুন। কিছু সুরক্ষিত অডিও ক্যাপচার হয় না।",
            "Input আছে কিন্তু Mix নীরব হলে Apps-এর মিউট ও Output দেখুন। আলাদা রুট থাকলে অচেনা অডিও বাদ যায়। Mix আছে কিন্তু Output নীরব হলে Master volume ও ডিভাইসের মিউট দেখুন।",
            "Output আছে অথচ শুনছেন না? ডিভাইসের ভলিউম ও সংযোগ দেখুন। ভুল স্পিকারে বাজলে Apps → Output পরীক্ষা করে Re-Sync চাপুন।"
        ],tab:"Live"),
        Lesson(title:"অ্যাপ থেকে স্পিকার বাছুন",icon:"square.grid.3x3",lines:[
            "বড় উইন্ডোতে Apps → Routing Matrix খুলুন। প্রয়োজনে Enable App routes to edit চাপুন। অ্যাপের সারিতে প্রতিটি স্পিকারের টিক আলাদাভাবে বদলান।",
            "প্রথম সম্পাদনায় টিক দেওয়া গ্রুপ থেকে শুরু হবে। সব টিক তুললে অ্যাপটি নীরব থাকবে। Use default দিলে গ্রুপ অনুসরণ করবে। Undo দিয়ে সর্বশেষ টিক বদল ফেরান।",
            "সবুজ বিন্দু মিক্সে আসা সিগন্যাল দেখায়। শব্দ না পেলে Live → Why silent? অথবা Outputs-এ স্পিকারের স্লাইডার আইকন → Why silent? খুলুন।"
        ],tab:"Apps"),
        Lesson(title:"সেটআপ ও শর্টকাট",icon:"square.stack.3d.up",lines:[
            "স্পিকার, অ্যাপ রুট আর EQ সাজিয়ে Scenes → Save & manage scenes… খুলুন। নাম লিখে Save চাপুন। পরে Scenes থেকে নাম বাছুন। Undo scene change আগের সেটআপ ফেরাবে।",
            "Scenes বদলালেও Master, Master mute, বর্তমান ক্যালিব্রেশন ও Private লক বজায় থাকে। স্পিকার বা অ্যাপের নিজস্ব ভলিউম ও মিউট বদলাতে পারে।",
            "Apps-এ তারকা দিয়ে পছন্দের অ্যাপ ওপরে রাখুন। Scenes-এ সেটআপ অথবা পছন্দের অ্যাপ মিউটের জন্য Shortcut বাছুন। Control + Option + Command ও ১–৯ থেকে বাছা নম্বর চাপুন।"
        ],tab:"Scenes"),
        Lesson(title:"Solo, Private ও Auto Duck",icon:"headphones",lines:[
            "একটি অ্যাপ বা স্পিকার শুনতে Solo চাপুন। End solo আগের রুট ফেরায়। আগে মিউট করা শব্দ মিউটই থাকবে।",
            "Apps → Private থেকে নিজের হেডসেটটি বাছুন। Bluetooth বা USB স্পিকারও তালিকায় থাকতে পারে। লক করা অ্যাপটি Sync চলাকালে ওই ডিভাইস ছাড়া নীরব থাকবে। Sync বন্ধের আগে কল থামান।",
            "Zoom-এ Auto Duck → Priority, Spotify-তে Lower music বাছুন। Zoom-এর যেকোনো জোরালো অডিওতে শুধু একই আউটপুটের গান কমবে। Off দিলে বন্ধ হবে।"
        ],tab:"Apps"),
        Lesson(title:"সিঙ্কের মাপ ও লগইন",icon:"clock",lines:[
            "Live → Sync check খুলে আগের ও সর্বশেষ মাপ দেখুন। স্পিকার বদলালে একই মাইক ও একই অবস্থান ব্যবহার করে আবার Auto Calibrate করুন।",
            "Mac → Open at Login-এ টিক দিন। অনুমোদন বাকি থাকলে Open Login Items… থেকে HMH AudioSync অনুমোদন করুন। মেনুবার আইকনে রাইট-ক্লিক করেও টিক দিতে বা তুলতে পারবেন।",
            "অনুমোদন পেলে পরেরবার অ্যাপ চালু হলেই সেভ করা আউটপুটে সিঙ্ক শুরু হবে। স্পিকার দেরিতে যুক্ত হলে Waiting for outputs দেখাবে। Stop Sync চাপলে অপেক্ষাও থামবে।"
        ],tab:"Mac"),
        Lesson(title:"বন্ধ করুন ও ফিরে আসুন",icon:"stop.circle",lines:[
            "মেনু বারের তরঙ্গ চিহ্নে ক্লিক করলে ছোট মিক্সার খুলবে। কোণার দুই তীর চাপলে একই ট্যাব ফুলস্ক্রিনে খুলবে। বাইরে ক্লিক করে ছোট মিক্সার বন্ধ করলেও সিঙ্ক চলবে।",
            "তরঙ্গ চিহ্নে রাইট-ক্লিক বা Control-ক্লিক করলে তিন ডটের মেনু পাবেন। সাধারণ উইন্ডো খুলতে Open Mixer Window চাপুন।",
            "গান থামিয়ে Mac-এর আগের আউটপুটে ফিরুন। Stop Sync চাপুন। পুরো অ্যাপ বন্ধ করতে … → Quit HMH AudioSync চাপুন।",
            "আবার চালু করলে গ্রুপ, অ্যাপের রুট, EQ ও সময় সেভ থাকবে। Open at Login বন্ধ থাকলে Start Sync চাপুন। বাংলা গাইড বোতামে আবার এই ধাপগুলো পাবেন।"
        ],tab:"Outputs")
    ]
}

struct GuideView: View {
    @Environment(\.controlSize) private var size
    @ObservedObject var app: Controller
    var body: some View {
        let step=Lesson.steps[app.guideStep]
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("বাংলা ব্যবহার নির্দেশিকা").font(.headline)
                Spacer()
                Text("ধাপ \(app.guideStep+1) / \(Lesson.steps.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value:Double(app.guideStep+1),total:Double(Lesson.steps.count))
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Label(step.title,systemImage:step.icon).font(.title2.bold())
                    ForEach(step.lines.indices,id:\.self) { i in
                        HStack(alignment:.top,spacing:10) {
                            Image(systemName:"\(i+1).circle.fill").foregroundStyle(Color.accentColor)
                            Text(step.lines[i]).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    if app.guideStep == 1 {
                        Button("System Audio Permission…") { openSettings("com.apple.preference.security?Privacy_ScreenCapture") }
                    }
                    Button("\(step.tab) খুলুন →") { app.tab=step.tab }.buttonStyle(.link)
                }.font(.system(size:15)).padding(16).frame(maxWidth:.infinity,alignment:.leading)
                    .background(.background.opacity(0.7),in:RoundedRectangle(cornerRadius:16))
            }.id(app.guideStep)
            HStack {
                Button("আগের ধাপ") { app.guideStep-=1 }.disabled(app.guideStep==0)
                Spacer()
                Button("মিক্সার খুলুন") { app.tab="Outputs" }
                Button(app.guideStep==Lesson.steps.count-1 ? "শেষ" : "পরের ধাপ") {
                    if app.guideStep==Lesson.steps.count-1 { app.guideStep=0; app.tab="Outputs" }
                    else { app.guideStep+=1 }
                }.buttonStyle(.borderedProminent)
            }.controlSize(size == .small ? .small:.large)
        }
    }
}

struct SignalMeter: View {
    let name: String
    let peak: Float
    var barOnly = false
    var body: some View {
        let db=20*log10(max(0.000001,Double(peak)))
        VStack(spacing:3) {
            if !barOnly {
                HStack {
                    Text(name).lineLimit(2)
                    Spacer()
                    Text(db < -100 ? "Silent" : String(format:"%.1f dBFS",db)).monospacedDigit()
                }.font(.callout)
            }
            ProgressView(value:min(1,max(0,(db+72)/72)))
                .accessibilityLabel(name).help(name)
        }
    }
}

struct LiveView: View {
    @Environment(\.controlSize) private var size
    @ObservedObject var app: Controller
    var body: some View {
        let v=app.signals
        let compact = size == .small
        ScrollView {
            VStack(alignment:.leading,spacing:compact ? 6:12) {
                DisclosureGroup("Sync check · timing history") { SyncCheck(app:app).padding(.vertical,6) }
                if !compact { Text("Live signal path").font(.headline) }
                Text(app.advice).fixedSize(horizontal:false,vertical:true)
                if let e=app.engine {
                    Text(String(format:"%.1f kHz  ·  %d stereo taps  ·  %llu frames",e.rate/1000,v.raw.count,v.captured))
                    SignalMeter(name:"Input · before mute",peak:v.strongest)
                    if v.raw.count > 1 {
                        ForEach(v.sources.indices,id:\.self) { i in
                            let name=app.apps.first { $0.id==v.sources[i] }?.name ?? "App \(i+1)"
                            SignalMeter(name:name,peak:v.raw[i+1])
                        }
                    }
                    if app.mix.hasRoutes {
                        SignalMeter(name:"Unassigned · blocked",peak:v.raw.first ?? 0)
                    }
                    SignalMeter(name:"Mix · after app levels",peak:v.mix)
                    Divider()
                    ForEach(e.speakers) { d in
                        let effect=v.effects.contains(d.uid) ? "FX on" : "FX off"
                        SignalMeter(name:"Output · "+app.title(d.uid)+" · "+effect,peak:v.rendered[d.uid] ?? 0)
                        if app.signals.ducking.contains(d.uid) {
                            Label("Auto Duck · music reduced",systemImage:"speaker.wave.1").foregroundStyle(Color.accentColor)
                        }
                        let routed=app.apps.filter { (app.monitored.levels[$0.id]?.outputs ?? app.monitored.defaults).contains(d.uid) }
                        if let room=app.mix.rooms.first(where:{ $0.matches(d) }) {
                            DisclosureGroup("Why silent?") {
                                Text(app.whySilent(room))
                                Button("Edit route") { app.tab="Apps" }.buttonStyle(.link)
                            }
                        }
                        Text(routed.isEmpty ? "No identified app assigned" : "Assigned · "+routed.map(\.name).joined(separator:", "))
                            .foregroundStyle(.secondary)
                    }
                    Text("Output frames · "+v.frames.map(String.init).joined(separator:" / "))
                    Text("Format errors \(v.errors)  ·  Clock resets \(v.resets)")
                }
                if app.requested { Button("Re-Sync") { app.rebuild(forceCapture:true) }.disabled(app.busy) }
                else { Button("Outputs খুলুন →") { app.tab="Outputs" }.buttonStyle(.link) }
                Text("মিটার অডিও বাফারের লেভেল দেখায়। স্পিকারে শব্দ শোনা বা অনুমতির স্থায়ী অবস্থা নিশ্চিত করে না।").foregroundStyle(.secondary)
                Button("System Audio Permission…") { openSettings("com.apple.preference.security?Privacy_ScreenCapture") }
            }.font(.callout).padding(compact ? 6:12).frame(maxWidth:.infinity,alignment:.leading)
                .background(.background.opacity(0.6),in:RoundedRectangle(cornerRadius:12))
        }
    }
}
