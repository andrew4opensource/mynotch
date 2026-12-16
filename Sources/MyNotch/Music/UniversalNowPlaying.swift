import Foundation

enum UniversalMessage: Equatable, Sendable {
    case track(Track?)
    case artwork(TrackIdentity, Data)

    private struct Payload: Decodable {
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
        var elapsed: Double?
        var rate: Double?
        var timestamp: Double?
        var playing: Bool?
        var bundle: String?
        var artwork: String?
    }

    static func parse(_ line: Data, now: Date = .now) -> UniversalMessage? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: line) else { return nil }
        guard let title = payload.title, !title.isEmpty else { return .track(nil) }
        let identity = TrackIdentity(title: title, artist: payload.artist ?? "", album: payload.album ?? "")
        if let artwork = payload.artwork {
            return Data(base64Encoded: artwork).map { .artwork(identity, $0) }
        }
        // Players disagree about the rate while paused, so the playing flag decides.
        let rate = payload.playing == true ? max(payload.rate ?? 1, 0) : 0
        return .track(Track(
            identity: identity,
            duration: payload.duration ?? 0,
            elapsed: payload.elapsed ?? 0,
            timestamp: payload.timestamp.map(Date.init(timeIntervalSince1970:)) ?? now,
            rate: payload.playing == true && rate == 0 ? 1 : rate,
            bundleID: payload.bundle
        ))
    }
}

struct LineBuffer {
    private var data = Data()

    mutating func append(_ chunk: Data) -> [Data] {
        data.append(chunk)
        var lines: [Data] = []
        while let end = data.firstIndex(of: 0x0A) {
            lines.append(data.subdata(in: data.startIndex..<end))
            data.removeSubrange(data.startIndex...end)
        }
        return lines
    }
}

@MainActor
final class UniversalNowPlaying {
    private static let maximumFailures = 3

    var onMessage: (UniversalMessage) -> Void = { _ in }
    var onUnavailable: () -> Void = {}

    private let script: URL?
    private var process: Process?
    private var readTask: Task<Void, Never>?
    private var failures = 0

    init(script: URL? = Bundle.main.url(forResource: "nowplaying", withExtension: "js")) {
        self.script = script
    }

    func start() {
        guard process == nil else { return }
        guard let script else { return onUnavailable() }
        let process = Self.osascript(script, ["stream"])
        let pipe = Pipe()
        process.standardOutput = pipe
        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(chunk)
            }
        }
        do {
            try process.run()
        } catch {
            return onUnavailable()
        }
        self.process = process
        readTask = Task { [weak self] in
            var buffer = LineBuffer()
            for await chunk in chunks {
                for line in buffer.append(chunk) {
                    guard !Task.isCancelled, let message = UniversalMessage.parse(line) else { continue }
                    self?.onMessage(message)
                }
            }
            guard !Task.isCancelled else { return }
            await self?.restartAfterExit()
        }
    }

    func stop() {
        readTask?.cancel()
        process?.terminate()
        process = nil
        failures = 0
    }

    func send(_ command: PlayerCommand) {
        guard let script else { return }
        let arguments = switch command {
        case .togglePlayPause: ["command", "2"]
        case .next: ["command", "4"]
        case .previous: ["command", "5"]
        case let .seek(position): ["seek", String(position)]
        }
        try? Self.osascript(script, arguments).run()
    }

    private func restartAfterExit() async {
        process = nil
        failures += 1
        onMessage(.track(nil))
        guard failures < Self.maximumFailures else { return onUnavailable() }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        start()
    }

    private static func osascript(_ script: URL, _ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}
