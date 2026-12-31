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

// Only local links receive the fixed-size HMH discovery question. No pairing
// material or audio is ever sent over this UDP channel.
final class PhoneDiscovery {
    private let source:DispatchSourceRead
    init?(name:String,queue:DispatchQueue,loopback:Bool=false) {
        let fd=socket(AF_INET,SOCK_DGRAM,0)
        guard fd>=0 else { return nil }
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET)
        addr.sin_addr.s_addr=loopback ? inet_addr("127.0.0.1"):INADDR_ANY
        addr.sin_port=UInt16(47728).bigEndian
        let bound=withUnsafePointer(to:&addr) {
            $0.withMemoryRebound(to:sockaddr.self,capacity:1) { bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound==0,fcntl(fd,F_SETFL,O_NONBLOCK)==0 else { close(fd); return nil }
        source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:queue)
        source.setCancelHandler { close(fd) }
        var since=Date(), count=0
        source.setEventHandler {
            var buf=[UInt8](repeating:0,count:80), from=sockaddr_in()
            var size=socklen_t(MemoryLayout<sockaddr_in>.size)
            let n=withUnsafeMutablePointer(to:&from) {
                $0.withMemoryRebound(to:sockaddr.self,capacity:1) { recvfrom(fd,&buf,buf.count,0,$0,&size) }
            }
            guard n==41,buf.prefix(5).elementsEqual("HMH? ".utf8) else {return}
            let nonce=String(decoding:buf[5..<41],as:UTF8.self)
            guard UUID(uuidString:nonce) != nil else { return }
            if Date().timeIntervalSince(since)>1 { count=0;since=Date() }
            guard count<32 else {return}
            count+=1
            // Restrict replies to directly attached interfaces.
            var head:UnsafeMutablePointer<ifaddrs>?
            guard getifaddrs(&head)==0, let first=head else { return }
            defer { freeifaddrs(first) }
            let local=sequence(first:first,next:{$0.pointee.ifa_next}).contains { p in
                let d=p.pointee
                guard String(cString:d.ifa_name).hasPrefix(loopback ? "lo":"en"),
                      let a=d.ifa_addr,Int32(a.pointee.sa_family)==AF_INET,let mask=d.ifa_netmask else { return false }
                func ip(_ ptr:UnsafeMutablePointer<sockaddr>)->UInt32 {
                    ptr.withMemoryRebound(to:sockaddr_in.self,capacity:1){ $0.pointee.sin_addr.s_addr }
                }
                return (ip(a)^from.sin_addr.s_addr) & ip(mask) == 0
            }
            guard local else {return}
            let reply=Array("HMH2 \(nonce) \(name)".utf8)
            _=withUnsafePointer(to:&from) {
                $0.withMemoryRebound(to:sockaddr.self,capacity:1) { sendto(fd,reply,reply.count,0,$0,size) }
            }
        }
        source.resume()
    }
    deinit { source.cancel() }
}

struct PairRequest: Identifiable,Equatable {
    let id:UUID
    let name:String
    let digits:String
}
struct TrustedPhone: Identifiable,Equatable,Codable {
    let id:String
    let name:String
    let uid:String
}

final class PhoneServer {
    typealias Update = (String,[Endpoint],[PairRequest],[TrustedPhone])->Void
    private let queue=DispatchQueue(label:"site.howlader.AudioSync.phones",qos:.userInitiated)
    private let listener:NWListener
    private var discovery:PhoneDiscovery?
    private var sockets=[UUID:NWConnection]()
    private var endpoints=[UUID:Endpoint]()
    private var update:Update?
    private var status="Starting…"
    private var stopped=false
    private let identity:P256.KeyAgreement.PrivateKey
    private let macName:String
    private let localTest:Bool
    private let defaults:UserDefaults?
    private var trusted:[TrustedPhone]
    private struct Waiting {
        let request:PairRequest
        let phone:TrustedPhone
        let key:SymmetricKey
    }
    private var pending=[UUID:Waiting]()
    private static let trustKey="AudioSync.phones.v2"
    init(localTest:Bool=false) throws {
        self.localTest=localTest
        defaults=localTest ? nil:.standard
        trusted=defaults?.data(forKey:Self.trustKey).flatMap {try? JSONDecoder().decode([TrustedPhone].self,from:$0)} ?? []
        if localTest { identity=P256.KeyAgreement.PrivateKey() }
        else {
            let fm=FileManager.default
            let dir=try fm.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                .appendingPathComponent("site.howlader.AudioSync",isDirectory:true)
            try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let url=dir.appendingPathComponent("phone-identity")
            if fm.fileExists(atPath:url.path) {
                identity=try P256.KeyAgreement.PrivateKey(rawRepresentation:Data(contentsOf:url))
            } else {
                identity=P256.KeyAgreement.PrivateKey()
                try identity.rawRepresentation.write(to:url,options:.withoutOverwriting)
                try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            }
        }
        let fingerprint=SHA256.hash(data:identity.publicKey.x963Representation).prefix(6).map{String(format:"%02x",$0)}.joined()
        var label=localTest ? "Test Mac":(Host.current().localizedName ?? "Mac")
        while label.utf8.count>40 {label.removeLast()}
        macName=fingerprint+" "+label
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
        if !localTest { listener.service = .init(name:"HMH2-"+fingerprint+"-"+label,type:"_hmhsync._tcp") }
    }
    var port:UInt16? { listener.port?.rawValue }
    var discoveryName:String { macName }
    func start(_ update:@escaping Update) {
        self.update=update
        listener.stateUpdateHandler={ [weak self] state in
            guard let self,!self.stopped else { return }
            switch state {
            case .ready:
                if !self.localTest, self.discovery==nil { self.discovery=PhoneDiscovery(name:self.macName,queue:self.queue) }
                self.status="Ready · "+String(self.macName.dropFirst(13))
                if self.discovery==nil && !self.localTest {self.status+=" · Bonjour only"}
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
    private func publish() {
        update?(status,endpoints.values.sorted { $0.uid<$1.uid },pending.values.map(\.request).sorted{$0.name<$1.name},trusted)
    }
    private func save() { defaults?.set(try? JSONEncoder().encode(trusted),forKey:Self.trustKey) }
    private func drop(_ id:UUID) {
        guard let c=sockets.removeValue(forKey:id) else { return }
        c.cancel()
        let waiting=pending.removeValue(forKey:id)
        let e=endpoints.removeValue(forKey:id)
        e?.phone?.close()
        if waiting != nil || e != nil { publish() }
    }
    private func shutdown() {
        stopped=true
        discovery=nil
        listener.cancel()
        for id in Array(sockets.keys) { drop(id) }
    }
    func stop() { queue.sync { update=nil; shutdown() } }
    func respond(_ id:UUID,allow:Bool) {
        queue.async {
            guard let w=self.pending[id] else {return}
            if !allow { self.drop(id);return }
            self.activate(id,w)
        }
    }
    func forget(_ phone:TrustedPhone) {
        queue.async {
            self.trusted.removeAll { $0.id==phone.id }
            self.save()
            for id in self.endpoints.filter({$0.value.uid==phone.uid}).keys {self.drop(id)}
            self.publish()
        }
    }
    private func activate(_ id:UUID,_ w:Waiting) {
        guard let c=sockets[id] else { return }
        pending[id]=nil
        let phone=w.phone
        if let old=endpoints.first(where:{$0.value.uid==phone.uid})?.key { drop(old) }
        trusted.removeAll { $0.id==phone.id || $0.uid==phone.uid }
        trusted.append(phone)
        save()
        let peer=PhonePeer(queue:queue,connection:c,key:w.key) { [weak self] in self?.drop(id) }
        var endpoint=Endpoint(uid:phone.uid,object:0,name:phone.name,transport:0,inputs:0,outputs:2,rate:48000,latency:95)
        endpoint.phone=peer
        endpoints[id]=endpoint
        peer.start()
        publish()
    }
    private func accept(_ c:NWConnection) {
        let id=UUID()
        sockets[id]=c
        let challenge=Data((0..<32).map { _ in UInt8.random(in:0...255) })
        let hello=Data("HMH2".utf8)+identity.publicKey.x963Representation+challenge
        c.stateUpdateHandler={ [weak self] state in
            switch state {
            case .failed,.cancelled: self?.drop(id)
            default: break
            }
        }
        c.start(queue:queue)
        c.send(content:hello,completion:.contentProcessed { [weak self] e in if e != nil { self?.drop(id) } })
        queue.asyncAfter(deadline:.now()+6) { [weak self] in
            if self?.endpoints[id]==nil && self?.pending[id]==nil {self?.drop(id)}
        }
        c.receive(minimumIncompleteLength:157,maximumLength:157) { [weak self,weak c] data,_,done,error in
            guard let self,let c,self.sockets[id] != nil else { return }
            guard let data,!done,error==nil,data.count==157,
                  let pub=try? P256.KeyAgreement.PublicKey(x963Representation:data.prefix(65)),
                  let agreement=try? self.identity.sharedSecretFromKeyAgreement(with:pub)
            else { self.drop(id);return }
            let transcript=hello+pub.x963Representation
            func key(_ role:String)->SymmetricKey {
                agreement.hkdfDerivedSymmetricKey(using:SHA256.self,salt:challenge,sharedInfo:transcript+Data(role.utf8),outputByteCount:32)
            }
            guard let box=try? AES.GCM.SealedBox(combined:data.suffix(92)),
                  let auth=try? AES.GCM.open(box,using:key("join")),
                  auth.count==64,auth.prefix(4)==Data("HMH2".utf8)
            else { self.drop(id);return }
            let fingerprint=SHA256.hash(data:pub.x963Representation).map { String(format:"%02x",$0) }.joined()
            let known=self.trusted.first(where:{$0.id==fingerprint})
            let original="android."+auth[4..<20].map {String(format:"%02x",$0)}.joined()
            let uid=known?.uid ?? (self.trusted.contains(where:{$0.uid==original}) ? "android."+fingerprint:original)
            let label=String(decoding:auth[20...].prefix { $0 != 0 },as:UTF8.self)
                .components(separatedBy:.controlCharacters).joined().trimmingCharacters(in:.whitespacesAndNewlines)
            let phone=TrustedPhone(id:fingerprint,name:label.isEmpty ? "Android":label,uid:uid)
            let digits=key("verify").withUnsafeBytes { b in
                String(format:"%06d",Int(b.loadUnaligned(as:UInt32.self).bigEndian)%1000000)
            }
            let w=Waiting(request:PairRequest(id:id,name:phone.name,digits:digits),phone:phone,key:key("audio"))
            c.receive(minimumIncompleteLength:1,maximumLength:1) { [weak self] _,_,_,_ in self?.drop(id) }
            if known != nil { self.activate(id,w);return }
            guard self.pending.count<4,!self.pending.values.contains(where:{$0.phone.uid==uid || $0.phone.id==fingerprint})
            else {self.drop(id);return}
            self.pending[id]=w
            self.publish()
            self.queue.asyncAfter(deadline:.now()+45) { [weak self] in if self?.pending[id] != nil {self?.drop(id)} }
        }
    }
}
