import Foundation

enum Tools {
    static func overrideKey(_ name: String) -> String { "toolPath.\(name)" }

    // Apps launched from Finder do not get the shell's PATH, so the usual install folders are searched.
    static func searchFolders(home: URL = .homeDirectory) -> [String] {
        let pythonVersions = (try? FileManager.default.contentsOfDirectory(atPath: "/Library/Frameworks/Python.framework/Versions")) ?? []
        return ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
            + pythonVersions.sorted(by: >).map { "/Library/Frameworks/Python.framework/Versions/\($0)/bin" }
            + [home.appending(path: ".local/bin").path]
    }

    static func locate(_ name: String, defaults: UserDefaults = .standard) -> URL? {
        let manager = FileManager.default
        if let custom = defaults.string(forKey: overrideKey(name)), manager.isExecutableFile(atPath: custom) {
            return URL(filePath: custom)
        }
        return searchFolders()
            .map { "\($0)/\(name)" }
            .first { manager.isExecutableFile(atPath: $0) }
            .map { URL(filePath: $0) }
    }

    static var processEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let existing = environment["PATH"].map { [$0] } ?? []
        environment["PATH"] = (searchFolders() + existing + ["/usr/bin", "/bin"]).joined(separator: ":")
        return environment
    }
}

struct RunningProcess: @unchecked Sendable {
    let process: Process

    init(_ process: Process) {
        self.process = process
    }

    func terminate() {
        if process.isRunning { process.terminate() }
    }
}
