import Foundation
import Network
import UIKit
import Combine

final class OCRServer: NSObject, ObservableObject {
    @Published var count = 0
    @Published var active = false
    @Published var ready = false
    @Published var status = "Stopped"
    @Published var url = ""
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private let worker = DispatchQueue(label: "ocr.worker")
    private var port: UInt16 = 53721
    private var generation = UUID()
    func refreshURL() { url = wifiIP().map { "http://\($0):\(port)/" } ?? "" }
    func start(_ p: UInt16) {
        stop(); port = p
        do {
            let l = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: p)!)
            listener = l; active = true; status = "Starting"; let g = generation
            l.stateUpdateHandler = { [weak self] state in
                guard let self = self, self.generation == g else { return }
                switch state {
                case .ready: self.ready = true; self.status = "Running"; self.refreshURL(); UIApplication.shared.isIdleTimerDisabled = true
                case .failed(let e): self.stop(); self.status = e.localizedDescription
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] c in
                guard let self = self, self.generation == g, self.connections.count < 8 else { c.cancel(); return }
                let id = UUID(); self.connections[id] = c
                c.start(queue: .main)
                DispatchQueue.main.asyncAfter(deadline: .now()+90) { [weak self] in self?.close(id) }
                self.receive(c, id, Data())
            }
            l.start(queue: .main)
        } catch { status = error.localizedDescription }
    }
    func stop() {
        generation = UUID(); listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }; connections.removeAll()
        count = 0; active = false; ready = false; url = ""; status = "Stopped"
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func close(_ id: UUID) { connections.removeValue(forKey: id)?.cancel() }
    private func reply(_ c: NWConnection, _ id: UUID, _ code: Int, _ type: String, _ body: Data) {
        guard connections[id] != nil else { return }
        let reason = [200:"OK",400:"Bad Request",404:"Not Found",413:"Payload Too Large",415:"Unsupported Media Type",429:"Too Many Requests",422:"Unprocessable Content"][code] ?? "Error"
        var packet = Data("HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n\r\n".utf8)
        packet.append(body)
        c.send(content: packet, completion: .contentProcessed { [weak self] _ in self?.close(id) })
    }
    private func json(_ c: NWConnection, _ id: UUID, _ code: Int, _ obj: [String: Any]) {
        reply(c,id,code,"application/json; charset=utf-8",(try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8))
    }
    private func receive(_ c: NWConnection, _ id: UUID, _ previous: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] bytes, _, done, error in
            guard let self = self, self.connections[id] != nil else { return }
            var data = previous; if let bytes = bytes { data.append(bytes) }
            func fail(_ code: Int, _ message: String) { self.json(c,id,code,["ok":false,"error":message]) }
            guard data.count <= 20*1024*1024+16384 else { fail(413,"Image too large"); return }
            guard let split = data.range(of: Data("\r\n\r\n".utf8)) else {
                if data.count > 16384 || done || error != nil { fail(400,"Invalid header") } else { self.receive(c,id,data) }; return
            }
            guard split.lowerBound <= 16384, let header = String(data: data[..<split.lowerBound], encoding: .utf8) else { fail(400,"Invalid header"); return }
            let lines = header.components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            guard first.count == 3 else { fail(400,"Invalid request"); return }
            var fields = [String:String]()
            for line in lines.dropFirst() { guard let i = line.firstIndex(of: ":") else { fail(400,"Invalid header"); return }; let key = line[..<i].lowercased(); if fields[key] != nil { fail(400,"Duplicate header"); return }; fields[key] = line[line.index(after:i)...].trimmingCharacters(in:.whitespaces) }
            guard fields["transfer-encoding"] == nil, let length = Int(fields["content-length"] ?? "0"), length >= 0 else { fail(400,"Content-Length required; chunked unsupported"); return }
            guard length <= 20*1024*1024 else { fail(413,"Image too large"); return }
            let method = String(first[0])
            guard let target = URLComponents(string: String(first[1])) else { fail(400,"Invalid URL"); return }
            let path = target.path
            if method == "GET" {
                switch path {
                case "/": self.reply(c,id,200,"text/html; charset=utf-8",Data(WebPage.html.utf8))
                case "/status": self.json(c,id,200,["ok":true,"count":self.count,"running":self.ready])
                case "/languages":
                    do { self.json(c,id,200,["ok":true,"languages":try Engine.supportedLanguages(),"default":Engine.defaults,"auto":true,"revision":3]) }
                    catch { fail(422,error.localizedDescription) }
                case "/version": self.json(c,id,200,["ok":true,"version":"1.0.1"])
                default: fail(404,"Not found")
                }; return
            }
            guard method == "POST", path == "/ocr" else { fail(404,"Not found"); return }
            guard length > 0, let type = fields["content-type"], type.hasPrefix("image/") || type == "application/octet-stream" else { fail(415,"Send raw image bytes"); return }
            guard data.count-split.upperBound >= length else { if done || error != nil { fail(400,"Incomplete body") } else { self.receive(c,id,data) }; return }
            let body = Data(data[split.upperBound..<(split.upperBound+length)])
            let params = (target.queryItems ?? []).filter { $0.name == "lang" }
            guard params.count <= 1 else { fail(400,"Duplicate lang parameter"); return }
            let raw = params.first?.value ?? (params.isEmpty ? Engine.defaults.joined(separator: ",") : "")
            let auto = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "auto"
            var languages = [String]()
            do {
                let supported = try Engine.supportedLanguages()
                let requested = auto ? supported : raw.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                for lang in requested {
                    guard let canonical = supported.first(where: { $0.caseInsensitiveCompare(lang) == .orderedSame }) else {
                        self.json(c,id,400,["ok":false,"error":"Unsupported language: \(lang)","languages":supported]); return
                    }
                    if !languages.contains(canonical) { languages.append(canonical) }
                }
                guard !languages.isEmpty else { fail(400,"No recognition languages"); return }
            } catch { fail(422,error.localizedDescription); return }
            let selectedLanguages = languages
            self.count += 1
            self.worker.async { [weak self] in
                let result = autoreleasepool { Engine.run(body, languages: selectedLanguages, auto: auto) }
                DispatchQueue.main.async { self?.json(c,id,(result["ok"] as? Bool == true) ? 200 : 422,result) }
            }
        }
    }
}
