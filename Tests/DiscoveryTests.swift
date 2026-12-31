import Foundation
@main struct Test {
    static func main() throws {
        let queue=DispatchQueue(label:"DiscoveryTest")
        let discovery=PhoneDiscovery(name:"123456789abc Studio Mac",queue:queue,loopback:true)!
        defer {withExtendedLifetime(discovery){}}
        let fd=socket(AF_INET,SOCK_DGRAM,0)
        defer {close(fd)}
        var timeout=timeval(tv_sec:1,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET)
        addr.sin_addr.s_addr=inet_addr("127.0.0.1")
        addr.sin_port=UInt16(47728).bigEndian
        func ask(_ question:String)->String {
            let request=Array(question.utf8)
            _=withUnsafePointer(to:&addr) {
                $0.withMemoryRebound(to:sockaddr.self,capacity:1) { sendto(fd,request,request.count,0,$0,socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
            var answer=[UInt8](repeating:0,count:256)
            let n=recv(fd,&answer,answer.count,0)
            return String(decoding:answer.prefix(max(n,0)),as:UTF8.self)
        }
        let nonce=UUID().uuidString
        precondition(ask("HMH? "+nonce)=="HMH2 "+nonce+" 123456789abc Studio Mac")
        precondition(ask("XXXX "+nonce).isEmpty)
        print("PASS: discovery UDP question, matching response, invalid query ignored on loopback")
    }
}
