import AppKit

@MainActor
enum SessionJumper {
    static func jump(to session: AgentSession) {
        guard let app = application(for: session.host) else { return }
        if let script = script(bundleID: app.bundleIdentifier, tty: session.host.tty) {
            var error: NSDictionary?
            NSAppleScript(source: script)?.executeAndReturnError(&error)
        }
        // Reopening through the workspace also brings the app forward from another Space.
        if let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    nonisolated static func bundleID(for host: AgentHost) -> String? {
        if let id = host.bundleID { return id }
        return switch host.termProgram {
        case "Apple_Terminal": "com.apple.Terminal"
        case "iTerm.app": "com.googlecode.iterm2"
        case "vscode": "com.microsoft.VSCode"
        case "ghostty": "com.mitchellh.ghostty"
        case "WarpTerminal": "dev.warp.Warp-Stable"
        default: nil
        }
    }

    nonisolated static func script(bundleID: String?, tty: String?) -> String? {
        guard let tty, tty.wholeMatch(of: /ttys[0-9]+/) != nil else { return nil }
        let device = "/dev/\(tty)"
        switch bundleID {
        case "com.apple.Terminal":
            return """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(device)" then
                            set selected of t to true
                            set index of w to 1
                        end if
                    end repeat
                end repeat
            end tell
            """
        case "com.googlecode.iterm2":
            return """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(device)" then
                                select w
                                select t
                                select s
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            """
        default:
            return nil
        }
    }

    private static func application(for host: AgentHost) -> NSRunningApplication? {
        if let id = bundleID(for: host),
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            return app
        }
        var pid = host.pid ?? 0
        while pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                return app
            }
            pid = parent(of: pid)
        }
        return nil
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbi_ppid)
    }
}
