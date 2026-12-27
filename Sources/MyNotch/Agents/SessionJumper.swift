import AppKit

@MainActor
enum SessionJumper {
    enum Destination: Equatable {
        case agentApp(String)
        case host
        case terminal
    }

    // A session is shown where it runs. Its own app stands in only when the place it ran in is gone.
    nonisolated static func destination(agent: String, hostBundleID: String?, installedApp: String?) -> Destination {
        if let hostBundleID {
            let isOwnApp = AgentIntegration(agent: agent)?.appBundleIDs.contains(hostBundleID) == true
            return isOwnApp ? .agentApp(hostBundleID) : .host
        }
        return installedApp.map(Destination.agentApp) ?? .terminal
    }

    static func jump(to session: AgentSession) {
        let workspace = NSWorkspace.shared
        let host = application(for: session.host)
        let installed = AgentIntegration(agent: session.key.agent)?.appBundleIDs
            .first { workspace.urlForApplication(withBundleIdentifier: $0) != nil }

        switch destination(agent: session.key.agent, hostBundleID: host?.bundleIdentifier, installedApp: installed) {
        case let .agentApp(bundleID):
            guard let app = workspace.urlForApplication(withBundleIdentifier: bundleID) else { return }
            let runsInApp = host != nil
            Task {
                let link = await Task.detached { SessionLink.url(for: session, runsInApp: runsInApp) }.value
                if let link {
                    _ = try? await workspace.open([link], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                } else {
                    _ = try? await workspace.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        case .host:
            guard let host else { return }
            if let script = script(bundleID: host.bundleIdentifier, tty: session.host.tty) {
                var error: NSDictionary?
                NSAppleScript(source: script)?.executeAndReturnError(&error)
            }
            guard let url = host.bundleURL else { return }
            // Reopening through the workspace also brings the app forward from another Space.
            workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            if host.bundleIdentifier == OrcaWorkspace.bundleID {
                Task.detached { OrcaWorkspace.show(session, app: url) }
            }
        case .terminal:
            guard let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
            let folder = session.cwd.isEmpty ? URL.homeDirectory : URL(filePath: session.cwd)
            workspace.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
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
