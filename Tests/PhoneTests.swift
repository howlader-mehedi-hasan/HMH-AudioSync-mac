import Foundation

@main struct PhoneTests {
    static func main() throws {
        let server=try PhoneServer(localTest:true)
        let ready=DispatchSemaphore(value:0)
        let control=DispatchQueue(label:"test.control")
        final class State {
            var engine:Engine?
            var joined=0
            var priorID=""
        }
        let state=State()
        server.start { status,list in
            control.async {
                if status.hasPrefix("Listening") { ready.signal() }
                if list.count != 2 { state.engine?.close(); state.engine=nil; return }
                let devices=list.sorted { $0.name<$1.name }
                precondition(devices.allSatisfy { $0.kind == .phone && $0.speaker && $0.independentOnly })
                var mix=Mix()
                mix.discover(devices)
                mix.choose(devices[0].uid,selected:true,devices:devices)
                mix.setApp("split",AppLevel(outputs:[devices[1].uid]))
                precondition(mix.active(devices).count==2)
                precondition(mix.active([devices[0]])==[devices[0]] && mix.inputMix.levels["split"]?.outputs==[devices[1].uid])
                state.joined+=1
                if state.joined==2 { precondition(state.priorID==devices[1].uid) }
                state.priorID=devices[1].uid
                let engine=try! Engine(devices,systemAudio:false)
                state.engine=engine
                engine.set(0,gain:0.85,delay:0)
                engine.set(1,gain:0.3,delay:0)
                if state.joined==1 {
                    engine.ping(0,when:ASClock()+0.2)
                    control.asyncAfter(deadline:.now()+0.5) {
                        if state.engine === engine { engine.ping(1,when:ASClock()+0.2) }
                    }
                } else { engine.ping(1,when:ASClock()+0.2) }
            }
        }
        guard ready.wait(timeout:.now()+5) == .success,let port=server.port else { fatalError("Loopback listener unavailable") }
        let java=Process(),pipe=Pipe()
        java.executableURL=URL(fileURLWithPath:"/usr/bin/java")
        java.arguments=["-cp",".build/phoneclasses","site.howlader.receive.PairTest"]
        java.standardInput=pipe
        try java.run()
        pipe.fileHandleForWriting.write(Data("\(port)\n\(server.displayCode)\n".utf8))
        pipe.fileHandleForWriting.closeFile()
        java.waitUntilExit()
        server.stop()
        control.sync { state.engine?.close() }
        guard java.terminationStatus==0 && state.joined==2 else { exit(1) }
    }
}
