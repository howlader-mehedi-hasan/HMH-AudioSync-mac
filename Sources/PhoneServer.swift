import Foundation
import Network
import CryptoKit

// The server queue owns all connections and timers. Neither encryption nor
// network I/O runs in a hardware callback. Each phone has independent pulls.
final class PhonePeer: Equatable {
    static func ==(lhs:PhonePeer,rhs:PhonePeer)->Bool { lhs === rhs }
    typealias Pull = (inout [Float])->Void
    private let queue:DispatchQueue
    private let connection:NWConnection
    private let key:SymmetricKey
    private var pulls=[UUID:Pull]()
    private var timer:DispatchSourceTimer?
    private var tick=0, pending=0
    private var sequence:UInt64=0
    private var closed=false
    private var finish:()->Void
    private var scratch=[Float](repeating:0,count:960)
    private var mix=[Float](repeating:0,count:960)
    init(queue:DispatchQueue,connection:NWConnection,key:SymmetricKey,finish:@escaping ()->Void) {
        self.queue=queue; self.connection=connection; self.key=key; self.finish=finish
    }
    func attach(_ pull:@escaping Pull)->UUID {
        let id=UUID()
        queue.sync { pulls[id]=pull }
        return id
    }
    // A barrier before the engine can release an output route or resize a bus.
    func detach(_ id:UUID) { queue.sync { pulls[id]=nil } }
    func close() {
        closed=true
        timer?.cancel()
        timer=nil
        connection.cancel()
    }
    func start() {
        let t=DispatchSource.makeTimerSource(queue:queue)
        t.schedule(deadline:.now(),repeating:.milliseconds(10),leeway:.milliseconds(1))
        t.setEventHandler { [weak self] in self?.sendBlock() }
        timer=t
        t.resume()
    }
    private func sendBlock() {
        guard !closed else { return }
        defer { tick &+= 1 }
        // Idle heartbeats keep discovery separate from the decision to share audio.
        if pulls.isEmpty && tick%100 != 0 { return }
        for i in mix.indices { mix[i]=0 }
        for pull in pulls.values {
            pull(&scratch)
            for i in mix.indices { mix[i]+=scratch[i] }
        }
        if pending>=5 { return }
        sequence &+= 1
        var header:UInt64=pulls.isEmpty ? 0 : sequence.bigEndian
        var data=withUnsafeBytes(of:&header) { Data($0) }
        var samples=[Int16](repeating:0,count:960)
        for i in samples.indices where mix[i].isFinite {
            samples[i]=Int16(min(1,max(-1,mix[i]))*32767).littleEndian
        }
        samples.withUnsafeBytes { data.append(contentsOf:$0) }
        guard let block=try? AES.GCM.seal(data,using:key).combined else { finish(); return }
        pending+=1
        connection.send(content:block,completion:.contentProcessed { [weak self] error in
            guard let self else { return }
            self.pending-=1
            if error != nil && !self.closed { self.finish() }
        })
    }
}

final class PhoneServer {
    typealias Update = (String,[Endpoint])->Void
    private let queue=DispatchQueue(label:"site.howlader.AudioSync.phones",qos:.userInitiated)
    private let listener:NWListener
    private var sockets=[UUID:NWConnection]()
    private var endpoints=[UUID:Endpoint]()
    private var update:Update?
    private var status="Starting…"
    private var stopped=false
    private let code:String
    var displayCode:String { stride(from:0,to:code.count,by:4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator:" ") }
    private let localTest:Bool
    init(localTest:Bool=false) throws {
        self.localTest=localTest
        let alphabet=Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        code=String((0..<28).map { _ in alphabet.randomElement()! })
        let tcp=NWProtocolTCP.Options()
        tcp.noDelay=true
        tcp.enableKeepalive=true
        tcp.keepaliveIdle=5
        tcp.keepaliveInterval=2
        tcp.keepaliveCount=3
        let parameters=NWParameters(tls:nil,tcp:tcp)
        if localTest { parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:0) }
        else { parameters.prohibitedInterfaceTypes=[.cellular,.other] }
        listener=try NWListener(using:parameters,on:localTest ? .any:47727)
        if !localTest { listener.service = .init(name:"HMH AudioSync",type:"_hmhsync._tcp") }
    }
    var port:UInt16? { listener.port?.rawValue }
    static func addresses()->String {
        var head:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head)==0, let first=head else { return "" }
        defer { freeifaddrs(first) }
        var addresses=[String]()
        for p in sequence(first:first,next:{$0.pointee.ifa_next}) {
            let d=p.pointee
            guard String(cString:d.ifa_name).hasPrefix("en"),let a=d.ifa_addr,Int32(a.pointee.sa_family)==AF_INET else { continue }
            var buf=[CChar](repeating:0,count:Int(NI_MAXHOST))
            if getnameinfo(a,socklen_t(a.pointee.sa_len),&buf,socklen_t(buf.count),nil,0,NI_NUMERICHOST)==0 {
                addresses.append(String(cString:buf))
            }
        }
        return addresses.joined(separator:" · ")
    }
    func start(_ update:@escaping Update) {
        self.update=update
        listener.stateUpdateHandler={ [weak self] state in
            guard let self,!self.stopped else { return }
            switch state {
            case .ready: self.status="Listening · "+(self.localTest ? "localhost":Self.addresses())
            case .failed(let error): self.status=error.localizedDescription; self.shutdown()
            case .waiting(let error): self.status=error.localizedDescription
            default: return
            }
            self.publish()
        }
        listener.newConnectionHandler={ [weak self] c in
            guard let self,!self.stopped,self.sockets.count<16 else { c.cancel(); return }
            self.accept(c)
        }
        listener.start(queue:queue)
    }
    private func publish() { update?(status,endpoints.values.sorted { $0.uid<$1.uid }) }
    private func drop(_ id:UUID) {
        guard let c=sockets.removeValue(forKey:id) else { return }
        c.cancel()
        if let e=endpoints.removeValue(forKey:id) { e.phone?.close(); publish() }
    }
    private func shutdown() {
        stopped=true
        listener.cancel()
        for id in Array(sockets.keys) { drop(id) }
    }
    func stop() { queue.sync { update=nil; shutdown() } }
    private func accept(_ c:NWConnection) {
        let id=UUID()
        sockets[id]=c
        let challenge=Data((0..<32).map { _ in UInt8.random(in:0...255) })
        let secret=SymmetricKey(data:Data(code.utf8))
        let session=SymmetricKey(data:Data(HMAC<SHA256>.authenticationCode(for:challenge,using:secret)))
        c.stateUpdateHandler={ [weak self] state in
            switch state {
            case .failed,.cancelled: self?.drop(id)
            default: break
            }
        }
        c.start(queue:queue)
        c.send(content:challenge,completion:.contentProcessed { [weak self] e in if e != nil { self?.drop(id) } })
        queue.asyncAfter(deadline:.now()+6) { [weak self] in if self?.endpoints[id]==nil { self?.drop(id) } }
        c.receive(minimumIncompleteLength:92,maximumLength:92) { [weak self,weak c] data,_,done,error in
            guard let self,let c,self.sockets[id] != nil else { return }
            guard let data, !done, error==nil, data.count==92,
                  let box=try? AES.GCM.SealedBox(combined:data),
                  let auth=try? AES.GCM.open(box,using:session),
                  auth.count==64,auth.prefix(4)==Data("HMH1".utf8) else { self.drop(id); return }
            let uid="android."+auth[4..<20].map { String(format:"%02x",$0) }.joined()
            let label=String(decoding:auth[20...].prefix { $0 != 0 },as:UTF8.self)
                .components(separatedBy:.controlCharacters).joined().trimmingCharacters(in:.whitespacesAndNewlines)
            if let old=self.endpoints.first(where:{$0.value.uid==uid})?.key { self.drop(old) }
            let peer=PhonePeer(queue:self.queue,connection:c,key:session) { [weak self] in self?.drop(id) }
            var endpoint=Endpoint(uid:uid,object:0,name:label.isEmpty ? "Android":label,transport:0,inputs:0,outputs:2,rate:48000,latency:95)
            endpoint.phone=peer
            self.endpoints[id]=endpoint
            peer.start()
            self.publish()
            c.receive(minimumIncompleteLength:1,maximumLength:1) { [weak self] _,_,_,_ in self?.drop(id) }
        }
    }
}
