import Foundation
import Network

struct Response {
    var data:Data
    var type:String
    var status:Int
    init(_ data: Data, _ type:String, _ status:Int=200) {
        self.data=data;self.type=type;self.status=status
    }
    static func json(_ object:Any, _ status:Int=200) -> Self {
        .init((try? JSONSerialization.data(withJSONObject:object)) ?? Data(), "application/json",status)
    }
    static func error(_ message:String,_ status:Int=400)->Self { .json(["error":message],status) }
}
struct Request {
    var method:String
    var path:String
    var auth:String
    var body:Data
}
final class Server: @unchecked Sendable {
    typealias Handler = @MainActor (Request) async -> Response
    private var listener:NWListener?
    private var clients=[UUID:NWConnection]()
    private let handler:Handler
    init(ip:String, port:UInt16, ready:@escaping @MainActor (String?)->Void, handle:@escaping Handler) throws {
        handler=handle
        let p=NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host:NWEndpoint.Host(ip),port:NWEndpoint.Port(rawValue:port)!)
        let listener = try NWListener(using:p)
        self.listener=listener
        listener.stateUpdateHandler = { [weak self] state in
            guard self?.listener != nil else {return}
            switch state {
            case .ready: Task { @MainActor in ready(nil) }
            case .failed(let e), .waiting(let e): Task { @MainActor in ready(e.localizedDescription) }
            default:break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self,self.listener != nil,self.clients.count < 24 else {conn.cancel();return}
            let id=UUID()
            self.clients[id]=conn
            conn.start(queue:.main)
            self.read(id,Data())
            DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in self?.close(id) }
        }
        listener.start(queue:.main)
    }
    func stop(){
        listener?.cancel();listener=nil
        for c in clients.values {c.cancel()}
        clients.removeAll()
    }
    private func close(_ id:UUID){clients.removeValue(forKey:id)?.cancel()}
    private func read(_ id:UUID,_ prev:Data){
        clients[id]?.receive(minimumIncompleteLength:1,maximumLength:32768){[weak self] data,_,done,err in
            guard let self else {return}
            guard err == nil, let data else {self.close(id);return}
            let buf=prev+data
            guard buf.count<=32768 else {self.close(id);return}
            guard let end=buf.range(of:Data("\r\n\r\n".utf8)) else {
                if done || buf.count>12000 { self.close(id) }else{ self.read(id,buf) }
                return
            }
            let lines=String(decoding:buf[..<end.lowerBound],as:UTF8.self).components(separatedBy:"\r\n")
            let first=lines[0].components(separatedBy:" ")
            guard first.count==3 else{self.close(id);return}
            var headers=[String:String]()
            for line in lines.dropFirst(){
                guard let cut=line.firstIndex(of:":") else{self.close(id);return}
                let name=line[..<cut].lowercased()
                if ["content-length","authorization"].contains(name),headers[name] != nil {self.close(id);return}
                headers[name]=line[line.index(after:cut)...].trimmingCharacters(in:.whitespaces)
            }
            guard headers["transfer-encoding"]==nil,let length=Int(headers["content-length"] ?? "0"),(0...18000).contains(length) else{self.close(id);return}
            if buf.count-end.upperBound<length{
                if done {self.close(id)}else{self.read(id,buf)}
                return
            }
            let req=Request(method:first[0],path:first[1],auth:headers["authorization"] ?? "",body:buf.subdata(in:end.upperBound..<(end.upperBound+length)))
            Task { @MainActor [self] in
                guard self.clients[id] != nil else{return}
                let reply=await self.handler(req)
                let head=[
                    "HTTP/1.1 \(reply.status) \(reply.status==200 ? "OK":"Error")",
                    "Connection: close","Content-Length: \(reply.data.count)","Content-Type: \(reply.type)",
                    "Cache-Control: no-store","Referrer-Policy: no-referrer","X-Content-Type-Options: nosniff",
                    "Content-Security-Policy: default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
                    "Cross-Origin-Resource-Policy: same-origin","",""
                ].joined(separator:"\r\n")
                self.clients[id]?.send(content:Data(head.utf8)+reply.data,completion:.contentProcessed{[weak self] _ in self?.close(id)})
            }
        }
    }
}
