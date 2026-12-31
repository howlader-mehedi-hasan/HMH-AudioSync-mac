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
            var approvals=Set<UUID>()
            var live=false
        }
        let state=State()
        server.start { status,list,requests,trusted in
            control.async {
                if status.hasPrefix("Ready") { ready.signal() }
                for request in requests where state.approvals.insert(request.id).inserted {
                    print("Verify",request.digits)
                    server.respond(request.id,allow:request.name != "Reject" && state.joined<2)
                }
                if list.count==1 && state.live && state.joined==2, let left=trusted.first(where:{$0.name=="Left"}) {
                    server.forget(left)
                }
                if list.count != 2 { state.live=false; state.engine?.close(); state.engine=nil; return }
                if state.live { return };state.live=true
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
        pipe.fileHandleForWriting.write(Data("\(port)\n\(server.discoveryName.prefix(12))\n".utf8))
        pipe.fileHandleForWriting.closeFile()
        java.waitUntilExit()
        server.stop()
        control.sync { state.engine?.close() }
        guard java.terminationStatus==0 && state.joined==2 && state.approvals.count==4 else { exit(1) }
    }
}
