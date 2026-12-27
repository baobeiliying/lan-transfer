import Foundation
import Network

struct SharedFile: Identifiable, Equatable, Sendable {
    let name: String
    let size: Int64
    let modified: Date
    let url: URL
    var id: String { name }
    var sizeText: String { size.formatted(.byteCount(style: .file)) }
    var ext: String {
        let e = url.pathExtension.uppercased()
        return e.isEmpty || e.count > 4 ? "文件" : e
    }
}

struct TransferInfo: Identifiable, Equatable, Sendable {
    enum State: Sendable { case active, done, broken }
    let id: Int
    let ip: String
    let name: String
    let fraction: Double
    let state: State
}

/// 给平板用的下载服务。所有状态都只在 queue 上读写。
final class FileServer: @unchecked Sendable {
    struct Snapshot: Equatable, Sendable {
        var port: UInt16?
        var devices: [String] = []
        var transfers: [TransferInfo] = []
    }

    private final class Transfer {
        let id: Int, ip: String, name: String, size: Int64
        var ranges: [Range<Int64>] = []
        var open = 0
        var done = false
        var touched = Date()
        init(id: Int, ip: String, name: String, size: Int64) {
            self.id = id; self.ip = ip; self.name = name; self.size = size
        }
        /// 分段下载、断点续传时，同一段不会重复算
        func add(_ r: Range<Int64>) {
            var merged: [Range<Int64>] = []
            for x in (ranges + [r]).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = merged.last, x.lowerBound <= last.upperBound {
                    merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, x.upperBound)
                } else { merged.append(x) }
            }
            ranges = merged
            touched = Date()
        }
        var received: Int64 { ranges.reduce(0) { $0 + $1.upperBound - $1.lowerBound } }
    }

    private struct Request {
        let method: String, path: String, headers: [String: String]
    }

    static let firstPort: UInt16 = 8000
    private let queue = DispatchQueue(label: "lan-transfer.server", qos: .userInitiated)
    private var listener: NWListener?
    private var port: UInt16?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var files: [SharedFile] = []
    private var revision = 0
    private var devices: [String: Date] = [:]
    private var transfers: [Transfer] = []
    private var nextID = 0

    // MARK: 开关

    func setFiles(_ new: [SharedFile]) {
        queue.async {
            guard new != self.files else { return }
            self.files = new
            self.revision += 1
        }
    }

    func start(_ completion: @escaping @Sendable (Result<UInt16, Error>) -> Void) {
        queue.async {
            if let p = self.port { completion(.success(p)); return }
            self.devices = [:]
            self.transfers = []
            self.listen(on: Self.firstPort, completion)
        }
    }

    private func listen(on number: UInt16, _ completion: @escaping @Sendable (Result<UInt16, Error>) -> Void) {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 4
        let params = NWParameters(tls: nil, tcp: tcp)
        params.allowLocalEndpointReuse = true // 关了马上再开，端口不变
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }

        let l: NWListener
        do { l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: number)!) } catch {
            completion(.failure(error)); return
        }
        var settled = false
        let next: (Error) -> Void = { error in
            guard !settled else { return }
            settled = true
            l.cancel()
            self.listener = nil
            // 端口被别的软件占了就往后换一个
            if number < Self.firstPort + 19 { self.listen(on: number + 1, completion) } else { completion(.failure(error)) }
        }
        l.stateUpdateHandler = { state in
            switch state {
            case .ready:
                guard !settled else { return }
                settled = true
                self.port = number
                completion(.success(number))
            case .waiting(let e): next(e)
            case .failed(let e):
                if settled, self.listener === l { self.shutDown() } else { next(e) }
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener = l
        l.start(queue: queue)
    }

    func stop() {
        queue.sync { shutDown() }
    }

    private func shutDown() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        port = nil
        connections.values.forEach { $0.forceCancel() }
        connections = [:]
        devices = [:]
    }

    func snapshot() -> Snapshot {
        queue.sync {
            let now = Date()
            return Snapshot(
                port: port,
                devices: devices.filter { now.timeIntervalSince($0.value) < 12 }.keys.sorted(),
                transfers: transfers.map { t in
                    let quiet = now.timeIntervalSince(t.touched)
                    let state: TransferInfo.State = t.done ? .done
                        : (port == nil || quiet > (t.open > 0 ? 10 : 4)) ? .broken : .active
                    let f = t.done ? 1 : t.size > 0 ? Double(t.received) / Double(t.size) : 0
                    // 只保留到百分之一，免得界面刷新太频繁
                    return TransferInfo(id: t.id, ip: t.ip, name: t.name, fraction: (f * 100).rounded(.down) / 100, state: state)
                })
        }
    }

    // MARK: 连接

    private func accept(_ c: NWConnection) {
        let key = ObjectIdentifier(c)
        connections[key] = c
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed: c.cancel()
            case .cancelled: self?.connections[key] = nil
            default: break
            }
        }
        c.start(queue: queue)
        var gotRequest = false
        queue.asyncAfter(deadline: .now() + 15) { if !gotRequest { c.cancel() } }
        readHead(c, Data()) { [weak self] request in
            gotRequest = true
            guard let self, let request else { c.cancel(); return }
            self.respond(c, request)
        }
    }

    private func readHead(_ c: NWConnection, _ soFar: Data, _ done: @escaping (Request?) -> Void) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, complete, error in
            var all = soFar
            if let data { all.append(data) }
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                done(Self.parse(all[all.startIndex..<end.lowerBound]))
            } else if error != nil || complete || all.count > 65_536 {
                done(nil)
            } else {
                self.readHead(c, all, done)
            }
        }
    }

    private static func parse(_ head: Data) -> Request? {
        let lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[1].hasPrefix("/") else { return nil }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let colon = l.firstIndex(of: ":") {
                headers[l[..<colon].lowercased()] = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let path = first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]
        return Request(method: String(first[0]), path: String(path), headers: headers)
    }

    private func address(of c: NWConnection) -> String {
        guard case .hostPort(let host, _) = c.endpoint else { return "未知" }
        return String("\(host)".split(separator: "%")[0])
    }

    private func respond(_ c: NWConnection, _ r: Request) {
        guard r.method == "GET" || r.method == "HEAD" else {
            reply(c, r, "405 Method Not Allowed", "text/plain; charset=utf-8", Data("不支持".utf8)); return
        }
        let ip = address(of: c)
        switch r.path {
        case "/":
            devices[ip] = Date()
            reply(c, r, "200 OK", "text/html; charset=utf-8", Data(TabletPage.html(files: files, revision: revision).utf8))
        case "/rev":
            devices[ip] = Date()
            reply(c, r, "200 OK", "text/plain; charset=utf-8", Data(String(revision).utf8))
        default:
            // 只认列表里有的文件名，别的路径一律没有
            if r.path.hasPrefix("/d/"), let name = String(r.path.dropFirst(3)).removingPercentEncoding,
               let file = files.first(where: { $0.name == name }) {
                devices[ip] = Date()
                send(file, to: c, r, ip)
            } else {
                reply(c, r, "404 Not Found", "text/plain; charset=utf-8", Data("没有这个文件".utf8))
            }
        }
    }

    private func head(_ status: String, _ fields: [(String, String)]) -> Data {
        let all = fields + [("Connection", "close"), ("X-Content-Type-Options", "nosniff")]
        return Data(("HTTP/1.1 \(status)\r\n" + all.map { "\($0.0): \($0.1)\r\n" }.joined() + "\r\n").utf8)
    }

    private func reply(_ c: NWConnection, _ r: Request, _ status: String, _ type: String, _ body: Data) {
        let h = head(status, [("Content-Type", type), ("Content-Length", String(body.count)), ("Cache-Control", "no-store")])
        c.send(content: r.method == "HEAD" ? h : h + body, completion: .contentProcessed { [weak self] e in
            if e == nil { self?.finish(c) } else { c.cancel() }
        })
    }

    /// 告诉对方发完了，等对方收完主动断开，避免最后一小段丢掉
    private func finish(_ c: NWConnection) {
        c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
        func drain() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, complete, error in
                if complete || error != nil { c.cancel() } else { drain() }
            }
        }
        drain()
        queue.asyncAfter(deadline: .now() + 60) { c.cancel() }
    }

    // MARK: 发文件

    static func parseRange(_ value: String, size: Int64) -> Range<Int64>?? {
        guard value.hasPrefix("bytes="), !value.contains(",") else { return .some(nil) }
        let parts = value.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return .some(nil) }
        if parts[0].isEmpty {
            guard let n = Int64(parts[1]) else { return .some(nil) }
            return n > 0 && size > 0 ? .some(max(0, size - n)..<size) : .none
        }
        guard let a = Int64(parts[0]) else { return .some(nil) }
        let b = Int64(parts[1]) ?? size - 1
        if !parts[1].isEmpty, Int64(parts[1]) == nil || b < a { return .some(nil) }
        return a < size ? .some(a..<min(b, size - 1) + 1) : .none
    }

    private func send(_ file: SharedFile, to c: NWConnection, _ r: Request, _ ip: String) {
        guard let handle = try? FileHandle(forReadingFrom: file.url) else {
            reply(c, r, "404 Not Found", "text/plain; charset=utf-8", Data("文件读不到了".utf8)); return
        }
        let size = file.size
        let tag = "\"\(size)-\(Int64(file.modified.timeIntervalSince1970 * 1000))\""
        var range = 0..<size
        var status = "200 OK"
        if let value = r.headers["range"], r.headers["if-range"].map({ $0 == tag }) ?? true {
            switch Self.parseRange(value, size: size) {
            case .none:
                try? handle.close()
                c.send(content: head("416 Range Not Satisfiable", [("Content-Range", "bytes */\(size)"), ("Content-Length", "0")]),
                       completion: .contentProcessed { [weak self] _ in self?.finish(c) })
                return
            case .some(nil): break
            case .some(let part?): range = part; status = "206 Partial Content"
            }
        }
        let isAPK = file.url.pathExtension.lowercased() == "apk"
        let plain = file.name.allSatisfy { $0.isASCII && $0 != "\"" && $0 != "\\" && $0 >= " " }
        var fields = [
            ("Content-Type", isAPK ? "application/vnd.android.package-archive" : "application/octet-stream"),
            ("Content-Length", String(range.count)),
            ("Accept-Ranges", "bytes"), ("ETag", tag), ("Cache-Control", "no-cache"),
            ("Content-Disposition", plain ? "attachment; filename=\"\(file.name)\"" : "attachment; filename*=UTF-8''\(TabletPage.encode(file.name))"),
        ]
        if status.hasPrefix("206") { fields.append(("Content-Range", "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)")) }
        let headData = head(status, fields)
        if r.method == "HEAD" {
            try? handle.close()
            c.send(content: headData, completion: .contentProcessed { [weak self] _ in self?.finish(c) })
            return
        }

        let t: Transfer
        if let old = transfers.first(where: { $0.ip == ip && $0.name == file.name }), !(old.done && old.open == 0), old.size == size {
            t = old
        } else {
            nextID += 1
            t = Transfer(id: nextID, ip: ip, name: file.name, size: size)
            transfers.insert(t, at: 0)
            if transfers.count > 30 { transfers.removeLast() }
        }
        t.open += 1
        t.touched = Date()

        let end = { (ok: Bool) in
            try? handle.close()
            t.open -= 1
            t.touched = Date()
            if t.received >= t.size { t.done = true }
            if ok { self.finish(c) } else { c.cancel() }
        }
        do { try handle.seek(toOffset: UInt64(range.lowerBound)) } catch { end(false); return }

        func pump(_ at: Int64) {
            guard at < range.upperBound else { end(true); return }
            let want = Int(min(512 * 1024, range.upperBound - at))
            guard let chunk = try? handle.read(upToCount: want), !chunk.isEmpty else { end(false); return }
            c.send(content: chunk, completion: .contentProcessed { error in
                if error != nil { end(false); return }
                let to = at + Int64(chunk.count)
                t.add(at..<to)
                pump(to)
            })
        }
        c.send(content: headData, completion: .contentProcessed { error in
            if error != nil { end(false) } else { pump(range.lowerBound) }
        })
    }
}
