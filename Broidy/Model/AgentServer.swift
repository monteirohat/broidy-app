import Foundation
import Network
import Observation
import BroidyCore

/// Broidy's MCP server: while it's on (and the app is open), an agent on
/// a computer of the same network works on the designs here.
///
/// The server itself is the engine's (`McpServer`): this is what's round
/// it. It listens for the agent (HTTP, each message a request), hands
/// the engine the designs there are, and keeps what there is to show of
/// it: where it's reached, who has reached it, and what they've done.
@Observable
final class AgentServer {
    enum State: Equatable {
        case off
        case starting
        case running
        /// On, and not running: why.
        case failed(String)
    }

    /// An agent that has called.
    struct Client: Identifiable, Equatable {
        let name: String
        /// When it last did.
        var seen: Date
        var id: String { name }
    }

    /// A tool an agent called.
    struct Call: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let tool: String
        /// The design it was about, by its name.
        let design: String?
        let failed: Bool
    }

    /// Where it listens.
    static let port: UInt16 = 7265
    /// How many of the latest calls are kept to show.
    private static let callsKept = 100

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var listener: AgentListener?
    @ObservationIgnored private var server: McpServer?
    @ObservationIgnored private let network = NWPathMonitor()

    /// Whether it's to run: remembered from one opening of the app to the
    /// next.
    var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: "mcpServer")
            if isOn {
                start()
            } else {
                stop()
            }
        }
    }

    private(set) var state = State.off
    /// This tablet's address on the network. None: it's on none.
    private(set) var host: String?
    /// What only someone told the address knows: the end of it.
    private(set) var code: String
    /// The agents that have called since the app was opened, the latest
    /// first.
    private(set) var clients: [Client] = []
    /// The tools they called, the latest first.
    private(set) var calls: [Call] = []
    private(set) var callCount = 0
    private(set) var requestCount = 0
    /// The tools an agent is offered.
    let tools: [McpTool] = mcpTools()

    /// Where an agent reaches it.
    var address: String? {
        host.map { "http://\($0):\(Self.port)\(path)" }
    }

    /// The end of the address: only there is an agent answered.
    private var path: String { "/mcp/\(code)" }

    init(library: Library, settings: AppSettings, defaults: UserDefaults = .standard) {
        self.library = library
        self.settings = settings
        self.defaults = defaults
        let kept = defaults.string(forKey: "mcpCode").flatMap { $0.count >= 8 ? $0 : nil }
        let code = kept ?? Self.newCode()
        self.code = code
        isOn = defaults.bool(forKey: "mcpServer")
        if kept == nil {
            defaults.set(code, forKey: "mcpCode")
        }
        // The tablet's address is another on another network.
        network.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in self?.host = AgentServer.localAddress() }
        }
        network.start(queue: .global(qos: .utility))
        if isOn {
            start()
        }
    }

    /// A code nobody would guess: letters and digits.
    private static func newCode() -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<16).map { _ in letters[Int.random(in: 0..<letters.count)] })
    }

    /// Another code, for an address that got to someone it shouldn't
    /// have: the one there was reaches nothing from here on.
    func renewCode() {
        code = Self.newCode()
        defaults.set(code, forKey: "mcpCode")
        listener?.move(to: path)
    }

    /// The app is in front again: put away, it stopped listening.
    func resume() {
        host = Self.localAddress()
        if isOn, state != .running, state != .starting {
            start()
        }
    }

    private func start() {
        stop()
        host = Self.localAddress()
        state = .starting
        if server == nil {
            // (The fonts there are to set words in: found before it asks.)
            Lettering.prepare()
            server = McpServer(
                designs: DesignShelf(library: library, settings: settings),
                lines: Lettering.fonts.filter(\.embroidery).map(\.family)
            )
        }
        guard let server else { return }
        do {
            let listener = try AgentListener(port: Self.port, path: path, server: server) { [weak self] event in
                Task { @MainActor in self?.heard(event) }
            }
            self.listener = listener
            listener.start()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func stop() {
        listener?.stop()
        listener = nil
        state = .off
    }

    /// What the listener has to tell.
    private func heard(_ event: AgentListener.Event) {
        switch event {
        case .ready:
            if isOn {
                state = .running
            }
        case .failed(let why):
            if isOn {
                listener?.stop()
                listener = nil
                state = .failed(why)
            }
        case .request(let client, let made):
            let now = Date()
            requestCount += 1
            if let client {
                clients.removeAll { $0.name == client }
                clients.insert(Client(name: client, seen: now), at: 0)
            }
            for call in made {
                callCount += 1
                calls.insert(Call(at: now, tool: call.tool, design: call.design.map(name(of:)), failed: call.failed), at: 0)
            }
            if calls.count > Self.callsKept {
                calls.removeLast(calls.count - Self.callsKept)
            }
        }
    }

    /// What a design is called, from how an agent said which.
    private func name(of said: String) -> String {
        library.designs.first { $0.id.uuidString == said }?.name ?? said
    }

    /// This tablet's address on its network: the Wi-Fi's, or a cable's.
    nonisolated static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  Int32(interface.ifa_flags) & (IFF_UP | IFF_LOOPBACK) == IFF_UP else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // (An address a network gave it: not one it gave itself.)
            if !text.hasPrefix("169.254.") {
                found.append((String(cString: interface.ifa_name), text))
            }
        }
        let wired = found.filter { $0.name.hasPrefix("en") }.sorted { $0.name < $1.name }
        return (found.first { $0.name == "en0" } ?? wired.first)?.address
    }
}

/// The app's designs, as the engine's server asks after them. It asks
/// from the thread an agent's message is answered on; the designs are
/// the main thread's.
nonisolated final class DesignShelf: McpDesigns, @unchecked Sendable {
    private let library: Library
    private let settings: AppSettings

    init(library: Library, settings: AppSettings) {
        self.library = library
        self.settings = settings
    }

    private func onMain<T: Sendable>(_ work: @MainActor () -> T) -> T {
        if Thread.isMainThread {
            return MainActor.assumeIsolated(work)
        }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(work) }
    }

    @MainActor private func design(_ id: String) -> DesignModel? {
        library.designs.first { $0.id.uuidString == id }
    }

    func listed() -> [McpListed] {
        onMain {
            library.recent.map {
                McpListed(
                    id: $0.id.uuidString, name: $0.name, inFront: library.open?.id == $0.id,
                    objects: UInt32($0.objects.count), hoopW: $0.hoop.width, hoopH: $0.hoop.height
                )
            }
        }
    }

    func revision(design: String) -> UInt64? {
        onMain { self.design(design)?.revision }
    }

    func read(design: String) -> McpRead? {
        onMain { self.design(design)?.told }
    }

    func apply(design: String, change: McpChange) -> [String]? {
        onMain { self.design(design)?.apply(change) }
    }

    func create(name: String, hoopW: Double, hoopH: Double) -> String? {
        onMain {
            let hoop = Hoop(width: hoopW, height: hoopH)
            guard hoop.isValid else { return nil }
            return library.create(name: name, hoop: hoop, unit: settings.unit, opening: false).id.uuidString
        }
    }

    func undo(design: String) -> Bool {
        onMain { self.design(design)?.undoLast() ?? false }
    }
}

/// Listens for an agent, and has the server answer it: HTTP, each of the
/// agent's messages a POST to the server's address, answered as JSON.
/// (The protocol's "streamable HTTP", as much of it as a server that
/// only answers needs: it has nothing to say unasked, so it opens no
/// stream.) One message at a time, in the order they come.
nonisolated final class AgentListener: @unchecked Sendable {
    enum Event: Sendable {
        case ready
        case failed(String)
        /// A message was answered: who sent it, and the tools it called.
        case request(client: String?, calls: [McpCall])
    }

    /// The most a request's head, and what follows it, may be.
    private static let mostHead = 16 * 1024
    private static let mostBody = 32 * 1024 * 1024

    private let queue = DispatchQueue(label: "broidy.mcp", qos: .userInitiated)
    private let listener: NWListener
    /// (The queue's, as what follows it is.)
    private var path: String
    private let server: McpServer
    private let tell: @Sendable (Event) -> Void
    /// Who each agent said it was, by what its requests say sent them.
    private var named: [String: String] = [:]
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    init(port: UInt16, path: String, server: McpServer, tell: @escaping @Sendable (Event) -> Void) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? .any)
        self.path = path
        self.server = server
        self.tell = tell
    }

    func start() {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.tell(.ready)
            case .failed(let error): self?.tell(.failed(error.localizedDescription))
            case .waiting(let error): self?.tell(.failed(error.localizedDescription))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.take(connection)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.stateUpdateHandler = nil
        listener.newConnectionHandler = nil
        listener.cancel()
        queue.async { [self] in
            for connection in connections.values {
                connection.cancel()
            }
            connections.removeAll()
        }
    }

    /// Answers at another address from here on, and no longer at the one
    /// there was.
    func move(to path: String) {
        queue.async { [self] in
            self.path = path
        }
    }

    private func take(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        read(connection, Data(), continued: false)
    }

    /// Reads on, and answers each whole request there is so far.
    private func read(_ connection: NWConnection, _ kept: Data, continued: Bool) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, ended, error in
            guard let self else { return }
            var buffer = kept
            var continued = continued
            if let data {
                buffer.append(data)
            }
            while true {
                switch HTTPRequest.read(buffer, mostHead: Self.mostHead, mostBody: Self.mostBody) {
                case .whole(let request, let length):
                    buffer.removeFirst(length)
                    continued = false
                    let answer = self.answer(request)
                    self.send(answer, on: connection, closing: request.closes)
                    if request.closes {
                        return
                    }
                    continue
                case .more(let expectsGoAhead):
                    // (curl waits to be told to go on, with a long message.)
                    if expectsGoAhead, !continued {
                        continued = true
                        connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                    }
                case .bad(let status):
                    self.send(HTTPAnswer(status: status), on: connection, closing: true)
                    return
                }
                break
            }
            if ended || error != nil {
                connection.cancel()
                return
            }
            self.read(connection, buffer, continued: continued)
        }
    }

    private func send(_ answer: HTTPAnswer, on connection: NWConnection, closing: Bool) {
        connection.send(content: answer.data(closing: closing), completion: .contentProcessed { _ in
            if closing {
                connection.cancel()
            }
        })
    }

    private func answer(_ request: HTTPRequest) -> HTTPAnswer {
        // Only at its address, which is what only its own agent is told.
        guard request.path == path || request.path == path + "/" else {
            return HTTPAnswer(status: 404)
        }
        // A page in a browser says where it's from: it isn't an agent.
        guard request.headers["origin"] == nil else {
            return HTTPAnswer(status: 403)
        }
        guard request.method == "POST" else {
            return HTTPAnswer(status: 405, headers: ["Allow": "POST"])
        }
        let reply = server.reply(message: String(decoding: request.body, as: UTF8.self))
        // Who it is: as it said when it began, or as its requests say.
        let sender = request.headers["user-agent"] ?? ""
        if let said = reply.client {
            named[sender] = said
        }
        let client = named[sender] ?? (sender.isEmpty ? nil : sender)
        tell(.request(client: client, calls: reply.calls))
        guard let body = reply.body else {
            return HTTPAnswer(status: 202)
        }
        return HTTPAnswer(status: 200, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
    }
}

/// A request, as HTTP/1.1 writes one.
nonisolated struct HTTPRequest {
    var method: String
    /// Where it's sent, without what's asked after a `?`.
    var path: String
    /// Its headers, their names in small letters.
    var headers: [String: String]
    var body: Data
    /// The sender wants no more said on this connection.
    var closes: Bool

    enum Read {
        /// A whole request, and how many bytes it was.
        case whole(HTTPRequest, Int)
        /// Not all there yet. (And the sender is waiting to be told to
        /// send the rest.)
        case more(expectsGoAhead: Bool)
        /// Not a request to answer: the status to refuse it with.
        case bad(Int)
    }

    static func read(_ data: Data, mostHead: Int, mostBody: Int) -> Read {
        let ending = Data("\r\n\r\n".utf8)
        guard let head = data.range(of: ending) else {
            return data.count > mostHead ? .bad(431) : .more(expectsGoAhead: false)
        }
        guard head.lowerBound - data.startIndex <= mostHead else { return .bad(431) }
        let lines = String(decoding: data[data.startIndex..<head.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return .bad(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let rest = data[head.upperBound...]
        let goAhead = headers["expect"]?.lowercased() == "100-continue"
        let body: Data
        let length: Int
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            switch unchunked(rest, most: mostBody) {
            case .whole(let whole, let used):
                (body, length) = (whole, used)
            case .more:
                return .more(expectsGoAhead: goAhead)
            case .bad:
                return .bad(400)
            }
        } else {
            guard let said = Int(headers["content-length"] ?? "0"), said >= 0 else { return .bad(400) }
            guard said <= mostBody else { return .bad(413) }
            guard rest.count >= said else { return .more(expectsGoAhead: goAhead) }
            (body, length) = (Data(rest.prefix(said)), said)
        }
        let target = String(first[1])
        let request = HTTPRequest(
            method: String(first[0]),
            path: String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""),
            headers: headers, body: body,
            closes: headers["connection"]?.lowercased() == "close" || first[2] == "HTTP/1.0"
        )
        return .whole(request, head.upperBound - data.startIndex + length)
    }

    private enum Chunks {
        case whole(Data, Int)
        case more
        case bad
    }

    /// What's sent in chunks, each with its length (in hex) before it,
    /// put together; and how many bytes that took.
    private static func unchunked(_ data: Data, most: Int) -> Chunks {
        let line = Data("\r\n".utf8)
        var body = Data()
        var at = data.startIndex
        while true {
            guard let end = data.range(of: line, in: at..<data.endIndex) else { return .more }
            let size = String(decoding: data[at..<end.lowerBound], as: UTF8.self).split(separator: ";").first ?? ""
            guard let count = Int(size.trimmingCharacters(in: .whitespaces), radix: 16), count >= 0 else { return .bad }
            guard body.count + count <= most else { return .bad }
            at = end.upperBound
            if count == 0 {
                // (Whatever is said after the last chunk, to the empty line.)
                guard let last = data.range(of: line, in: at..<data.endIndex) else { return .more }
                if last.lowerBound == at {
                    return .whole(body, last.upperBound - data.startIndex)
                }
                guard let trailers = data.range(of: Data("\r\n\r\n".utf8), in: at..<data.endIndex) else { return .more }
                return .whole(body, trailers.upperBound - data.startIndex)
            }
            guard data.endIndex - at >= count + 2 else { return .more }
            body.append(data[at..<(at + count)])
            at += count + 2
        }
    }
}

/// What's said back to a request.
nonisolated struct HTTPAnswer {
    var status: Int
    var headers: [String: String] = [:]
    var body = Data()

    private var reason: String {
        switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 413: "Content Too Large"
        case 431: "Request Header Fields Too Large"
        default: "Error"
        }
    }

    func data(closing: Bool) -> Data {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        var all = headers
        all["Content-Length"] = String(body.count)
        all["Cache-Control"] = "no-store"
        if closing {
            all["Connection"] = "close"
        }
        for (name, value) in all.sorted(by: { $0.key < $1.key }) {
            head += "\(name): \(value)\r\n"
        }
        return Data((head + "\r\n").utf8) + body
    }
}
