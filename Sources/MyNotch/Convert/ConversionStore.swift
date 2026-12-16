import AppKit
import Observation

struct ConversionJob: Identifiable, Equatable {
    let id = UUID()
    let kind: FileKind
    var inputs: [URL]
    var format: OutputFormat?
}

struct ConvertedFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var isSaved = false

    var name: String { url.lastPathComponent }
}

struct ConversionFailure: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let message: String
}

@MainActor
@Observable
final class ConversionStore {
    enum Notice: Equatable {
        case done, failed
    }

    static let noticeKey = "linkDownloadNoticeSeen"
    static let missingToolsMessage = "Links need yt-dlp and ffmpeg: brew install yt-dlp ffmpeg"
    static let lifetime: TimeInterval = 24 * 60 * 60
    private static let noticeDuration: Duration = .seconds(8)

    private(set) var jobs: [ConversionJob] = []
    private(set) var linkJobs: [LinkJob] = []
    private(set) var hasSeenLinkNotice: Bool
    private(set) var results: [ConvertedFile] = []
    private(set) var failures: [ConversionFailure] = []
    private(set) var runningID: ConversionJob.ID?
    private(set) var progress = 0.0
    private(set) var notice: Notice?
    private(set) var isPresented = false

    let ffmpeg: URL?
    let ghostscript: URL?
    let ytdlp: URL?

    @ObservationIgnored var keptFiles: () -> [URL] = { [] }
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let downloads: URL
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var probes: [LinkJob.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var cleanupTask: Task<Void, Never>?

    init(
        folder: URL = URL.applicationSupportDirectory.appending(path: "mynotch/Converted"),
        downloads: URL = .downloadsDirectory,
        ffmpeg: URL? = FFmpeg.locate(),
        ghostscript: URL? = Tools.locate("gs"),
        ytdlp: URL? = Tools.locate("yt-dlp"),
        pasteboard: NSPasteboard = .general,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        hasSeenLinkNotice = defaults.bool(forKey: Self.noticeKey)
        self.ytdlp = ytdlp
        self.pasteboard = pasteboard
        self.folder = folder
        self.downloads = downloads
        self.ffmpeg = ffmpeg
        self.ghostscript = ghostscript
    }

    var isBusy: Bool { runningID != nil }
    var hasContent: Bool { !jobs.isEmpty || !linkJobs.isEmpty || !results.isEmpty || !failures.isEmpty }
    var canDownloadLinks: Bool { ytdlp != nil && ffmpeg != nil }
    var awaitingLink: LinkJob? { linkJobs.first { $0.info != nil && !$0.isConfirmed } }
    var isReadingLink: Bool { linkJobs.contains { $0.info == nil } }
    var runningLink: LinkJob? { linkJobs.first { $0.id == runningID } }
    var runningActivity: String? {
        runningLink.map { "Downloading \($0.orderedOutputs.map(\.label).joined(separator: ", "))" } ?? running?.format?.activity
    }
    var awaitingChoice: ConversionJob? { jobs.first { $0.format == nil } }
    var running: ConversionJob? { jobs.first { $0.id == runningID } }
    var queuedCount: Int {
        jobs.filter { $0.format != nil && $0.id != runningID }.count + linkJobs.filter { $0.isConfirmed && $0.id != runningID }.count
    }

    func start() {
        cleanupTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.removeExpired()
                try? await Task.sleep(for: .seconds(60 * 60))
            }
        }
    }

    func stop() {
        cleanupTask?.cancel()
        jobs.removeAll { $0.id != runningID }
        linkJobs.removeAll { $0.id != runningID }
        probes.values.forEach { $0.cancel() }
        probes = [:]
        runner?.cancel()
    }

    func add(_ urls: [URL]) {
        clearNotice()
        let links = urls.filter { !$0.isFileURL }
        let urls = urls.filter(\.isFileURL)
        addLinks(links)
        for url in urls where FileKind(url: url) == nil {
            failures.append(ConversionFailure(name: url.lastPathComponent, message: "Not a supported file"))
        }
        for kind in FileKind.allCases {
            let inputs = urls.filter { FileKind(url: $0) == kind }
            guard !inputs.isEmpty else { continue }
            if let index = jobs.firstIndex(where: { $0.kind == kind && $0.format == nil }) {
                jobs[index].inputs += inputs.filter { !jobs[index].inputs.contains($0) }
            } else {
                jobs.append(ConversionJob(kind: kind, inputs: inputs))
            }
        }
        isPresented = true
    }

    func addLinks(_ links: [URL]) {
        guard !links.isEmpty else { return }
        guard canDownloadLinks, let ytdlp else {
            failures.append(ConversionFailure(name: "Link", message: Self.missingToolsMessage))
            isPresented = true
            return
        }
        for url in links where !linkJobs.contains(where: { $0.url == url }) {
            let job = LinkJob(url: url)
            linkJobs.append(job)
            probes[job.id] = Task { [weak self] in
                do {
                    let info = try await YTDLP.probe(url, using: ytdlp)
                    guard !Task.isCancelled else { return }
                    self?.finishProbe(job.id, info: info)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.failProbe(job, error)
                }
            }
        }
        isPresented = true
    }

    func toggle(_ output: LinkOutput, for id: LinkJob.ID) {
        guard let index = linkJobs.firstIndex(where: { $0.id == id && !$0.isConfirmed }) else { return }
        if linkJobs[index].outputs.contains(output) {
            linkJobs[index].outputs.remove(output)
        } else {
            linkJobs[index].outputs.insert(output)
        }
    }

    func acknowledgeLinkNotice() {
        hasSeenLinkNotice = true
        defaults.set(true, forKey: Self.noticeKey)
    }

    func download(_ id: LinkJob.ID) {
        guard hasSeenLinkNotice,
              let index = linkJobs.firstIndex(where: { $0.id == id && $0.info != nil && !$0.isConfirmed }),
              !linkJobs[index].outputs.isEmpty else { return }
        clearNotice()
        linkJobs[index].isConfirmed = true
        runNext()
    }

    func discardLink(_ id: LinkJob.ID) {
        guard id != runningID else { return }
        probes.removeValue(forKey: id)?.cancel()
        linkJobs.removeAll { $0.id == id }
    }

    private func finishProbe(_ id: LinkJob.ID, info: LinkInfo) {
        probes[id] = nil
        guard let index = linkJobs.firstIndex(where: { $0.id == id }) else { return }
        linkJobs[index].info = info
    }

    private func failProbe(_ job: LinkJob, _ error: Error) {
        probes[job.id] = nil
        linkJobs.removeAll { $0.id == job.id }
        failures.append(ConversionFailure(name: job.url.host() ?? job.url.absoluteString, message: error.localizedDescription))
    }

    func isAvailable(_ format: OutputFormat, for job: ConversionJob) -> Bool {
        format.isAvailable(for: job.inputs, hasFFmpeg: ffmpeg != nil, hasGhostscript: ghostscript != nil)
    }

    func missingTool(_ format: OutputFormat, for job: ConversionJob) -> String? {
        format.missingTool(for: job.inputs, hasFFmpeg: ffmpeg != nil, hasGhostscript: ghostscript != nil)
    }

    func choose(_ format: OutputFormat, for id: ConversionJob.ID) {
        guard let index = jobs.firstIndex(where: { $0.id == id && $0.format == nil }),
              isAvailable(format, for: jobs[index]) else { return }
        clearNotice()
        jobs[index].format = format
        runNext()
    }

    func discard(_ id: ConversionJob.ID) {
        guard id != runningID else { return }
        jobs.removeAll { $0.id == id }
    }

    func cancel() {
        runner?.cancel()
    }

    func present() {
        isPresented = true
    }

    func dismiss() {
        isPresented = false
        clearNotice()
        if !isBusy { clearResults() }
    }

    // A drag to the notch is usually meant for the Tray, so an idle machine steps aside without losing anything.
    func stepAsideIfIdle() {
        if !isBusy, awaitingChoice == nil, linkJobs.isEmpty { isPresented = false }
    }

    func clearResults() {
        results = []
        failures = []
    }

    func clearNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    func refresh() {
        let present = results.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if present != results { results = present }
    }

    func saveToDownloads(_ ids: [ConvertedFile.ID]) {
        for index in results.indices where ids.contains(results[index].id) && !results[index].isSaved {
            let url = results[index].url
            let target = Converter.unusedURL(url.deletingPathExtension().lastPathComponent, url.pathExtension, in: downloads)
            do {
                try FileManager.default.copyItem(at: url, to: target)
                results[index].isSaved = true
            } catch {
                failures.append(ConversionFailure(name: url.lastPathComponent, message: error.localizedDescription))
            }
        }
    }

    func removeExpired(now: Date = .now) {
        let manager = FileManager.default
        let kept = keptFiles().map { $0.resolvingSymlinksInPath().path }
        let batches = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for batch in batches {
            guard batch.lastPathComponent != runningID?.uuidString,
                  let created = try? batch.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  now.timeIntervalSince(created) > Self.lifetime else { continue }
            let files = (try? manager.contentsOfDirectory(at: batch, includingPropertiesForKeys: nil)) ?? []
            let expired = files.filter { !kept.contains($0.resolvingSymlinksInPath().path) }
            for url in expired.count == files.count ? [batch] : expired { try? manager.removeItem(at: url) }
        }
        refresh()
    }

    func waitUntilIdle() async {
        while let runner, isBusy { await runner.value }
    }

    private func runNext() {
        guard runningID == nil else { return }
        guard let job = jobs.first(where: { $0.format != nil }), let format = job.format else {
            return runNextLink()
        }
        runningID = job.id
        progress = 0
        runner = Task { [weak self] in
            await self?.run(job, to: format)
            self?.finish(job.id, wasCancelled: Task.isCancelled)
        }
    }

    private func runNextLink() {
        guard let job = linkJobs.first(where: \.isConfirmed), let ytdlp, let ffmpeg else { return }
        runningID = job.id
        progress = 0
        runner = Task { [weak self] in
            await self?.run(job, ytdlp: ytdlp, ffmpeg: ffmpeg)
            self?.finish(job.id, wasCancelled: Task.isCancelled)
        }
    }

    private func run(_ job: LinkJob, ytdlp: URL, ffmpeg: URL) async {
        let batch = folder.appending(path: job.id.uuidString)
        do {
            try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
        } catch {
            failures.append(ConversionFailure(name: job.name, message: error.localizedDescription))
            return
        }
        let outputs = job.orderedOutputs
        for (index, output) in outputs.enumerated() {
            guard !Task.isCancelled else { return }
            let count = Double(outputs.count)
            do {
                let made = try await YTDLP.download(output, from: job.url, into: batch, ytdlp: ytdlp, ffmpeg: ffmpeg) { [weak self] fraction in
                    Task { @MainActor in self?.report((Double(index) + fraction) / count, for: job.id) }
                }
                results += made.map { ConvertedFile(url: $0) }
            } catch {
                guard !Task.isCancelled else { return }
                failures.append(ConversionFailure(name: "\(job.name) (\(output.label))", message: error.localizedDescription))
            }
            report(Double(index + 1) / count, for: job.id)
        }
    }

    private func finish(_ id: UUID, wasCancelled: Bool) {
        jobs.removeAll { $0.id == id }
        linkJobs.removeAll { $0.id == id }
        runningID = nil
        progress = 0
        runNext()
        guard runningID == nil, !wasCancelled else { return }
        notice = results.isEmpty && !failures.isEmpty ? .failed : .done
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    private func run(_ job: ConversionJob, to format: OutputFormat) async {
        let batch = folder.appending(path: job.id.uuidString)
        do {
            try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
        } catch {
            failures.append(ConversionFailure(name: "Converter", message: error.localizedDescription))
            return
        }
        if job.kind == .image, format == .pdf {
            return await combine(job, into: batch)
        }
        var texts: [String] = []
        defer { if !Task.isCancelled { copy(texts) } }
        for (index, input) in job.inputs.enumerated() {
            guard !Task.isCancelled else { return }
            let count = Double(job.inputs.count)
            do {
                let outputs = try await Converter.convert(input, to: format, into: batch, ffmpeg: ffmpeg, ghostscript: ghostscript) { [weak self] fraction in
                    Task { @MainActor in self?.report((Double(index) + fraction) / count, for: job.id) }
                }
                results += outputs.map { ConvertedFile(url: $0) }
                if format == .text { texts += outputs.compactMap { try? String(contentsOf: $0, encoding: .utf8) } }
            } catch {
                guard !Task.isCancelled else { return }
                failures.append(ConversionFailure(name: input.lastPathComponent, message: error.localizedDescription))
            }
            report(Double(index + 1) / count, for: job.id)
        }
    }

    private func copy(_ texts: [String]) {
        guard !texts.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(texts.joined(separator: "\n\n"), forType: .string)
    }

    private func combine(_ job: ConversionJob, into batch: URL) async {
        do {
            let combined = try await Converter.combine(job.inputs, into: batch)
            results.append(ConvertedFile(url: combined.output))
            failures += combined.unreadable.map { ConversionFailure(name: $0.lastPathComponent, message: "Could not be read") }
        } catch {
            guard !Task.isCancelled else { return }
            failures.append(ConversionFailure(name: "Combined PDF", message: error.localizedDescription))
        }
    }

    private func report(_ value: Double, for id: ConversionJob.ID) {
        guard id == runningID, value - progress >= 0.01 || value >= 1 else { return }
        progress = min(1, value)
    }
}
