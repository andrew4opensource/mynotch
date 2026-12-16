import Foundation

final class AgentConnection: @unchecked Sendable {
    private let fd: Int32
    private let queue: DispatchQueue
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var request: HTTPRequest?
    private var onClose: (@MainActor @Sendable () -> Void)?
    private let onRequest: @MainActor @Sendable (HTTPRequest, AgentConnection) -> Void

    init(fd: Int32, queue: DispatchQueue, onRequest: @escaping @MainActor @Sendable (HTTPRequest, AgentConnection) -> Void) {
        self.fd = fd
        self.queue = queue
        self.onRequest = onRequest
    }

    func start() {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        // The handler keeps the connection alive until the source is cancelled.
        source.setEventHandler { self.read() }
        source.setCancelHandler { [fd] in Darwin.close(fd) }
        self.source = source
        source.resume()
    }

    func whenPeerCloses(_ handler: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            if self.source == nil {
                DispatchQueue.main.async { MainActor.assumeIsolated { handler() } }
            } else {
                self.onClose = handler
            }
        }
    }

    func respond(status: Int = 200, _ body: Data = Data()) {
        queue.async {
            guard self.source != nil else { return }
            let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\n"
                + "Content-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var remaining = Data(head.utf8) + body
            while !remaining.isEmpty {
                let written = remaining.withUnsafeBytes { Darwin.write(self.fd, $0.baseAddress, $0.count) }
                guard written > 0 else { break }
                remaining.removeFirst(written)
            }
            self.onClose = nil
            self.finish()
        }
    }

    private func read() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let count = Darwin.read(fd, &chunk, chunk.count)
        guard count > 0 else {
            if let onClose {
                DispatchQueue.main.async { MainActor.assumeIsolated { onClose() } }
            }
            onClose = nil
            finish()
            return
        }
        guard request == nil else { return }
        buffer.append(contentsOf: chunk[0..<count])
        switch HTTPRequest.parse(buffer) {
        case .incomplete:
            break
        case .invalid:
            finish()
        case let .complete(parsed):
            request = parsed
            buffer = Data()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onRequest(parsed, self) } }
        }
    }

    private func finish() {
        source?.cancel()
        source = nil
    }
}

final class AgentServer: @unchecked Sendable {
    enum Failure: Error, Equatable {
        case alreadyRunning
        case pathTooLong
        case system(Int32)
    }

    static var defaultSocketPath: String {
        URL.applicationSupportDirectory.appending(path: "mynotch/agent.sock").path(percentEncoded: false)
    }

    private let path: String
    private let queue = DispatchQueue(label: "mynotch.agent-server")
    private var source: DispatchSourceRead?

    init(path: String = AgentServer.defaultSocketPath) {
        self.path = path
    }

    func start(onRequest: @escaping @MainActor @Sendable (HTTPRequest, AgentConnection) -> Void) throws {
        let directory = URL(filePath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path(percentEncoded: false))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.pathTooLong }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)

        func withAddress(_ body: (UnsafePointer<sockaddr>) -> Int32) -> Int32 {
            withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body)
            }
        }

        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        let isLive = withAddress { connect(probe, $0, length) } == 0
        close(probe)
        guard !isLive else { throw Failure.alreadyRunning }
        unlink(path)

        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw Failure.system(errno) }
        guard withAddress({ bind(listener, $0, length) }) == 0, chmod(path, 0o600) == 0, listen(listener, 64) == 0 else {
            let code = errno
            close(listener)
            throw Failure.system(code)
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: queue)
        source.setEventHandler { [queue] in
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            AgentConnection(fd: client, queue: queue, onRequest: onRequest).start()
        }
        source.setCancelHandler { close(listener) }
        self.source = source
        source.resume()
    }

    func stop() {
        guard source != nil else { return }
        source?.cancel()
        source = nil
        unlink(path)
    }
}
