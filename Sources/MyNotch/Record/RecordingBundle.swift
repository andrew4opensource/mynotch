import Foundation

struct RecordingBundle: Equatable {
    let directory: URL

    var screenURL: URL { directory.appending(path: "screen.mp4") }
    var cameraURL: URL { directory.appending(path: "camera.mov") }

    static func create(in root: URL, id: UUID = UUID()) throws -> RecordingBundle {
        let bundle = RecordingBundle(directory: root.appending(path: id.uuidString))
        try FileManager.default.createDirectory(at: bundle.directory, withIntermediateDirectories: true)
        return bundle
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

struct EditSession: Identifiable, Equatable {
    let id = UUID()
    let bundle: RecordingBundle
    let output: URL
    var timeline: CameraTimeline
    var hasCamera: Bool
    var hasMicrophone = false
}

struct RecordingJournal: Codable, Equatable {
    var startedAt: Date
    var output: String
    var usesBundleFiles: Bool
    var hasCamera: Bool
    var hasMicrophone: Bool
    var timeline: CameraTimeline?
}

struct RecoverableRecording: Identifiable, Equatable {
    let bundle: RecordingBundle
    let journal: RecordingJournal

    var id: URL { bundle.directory }
    var output: URL { URL(filePath: journal.output) }
}

extension RecordingBundle {
    var journalURL: URL { directory.appending(path: "session.json") }

    func writeJournal(_ journal: RecordingJournal) {
        guard let data = try? JSONEncoder().encode(journal) else { return }
        try? data.write(to: journalURL, options: .atomic)
    }

    func readJournal() -> RecordingJournal? {
        (try? Data(contentsOf: journalURL)).flatMap { try? JSONDecoder().decode(RecordingJournal.self, from: $0) }
    }
}
