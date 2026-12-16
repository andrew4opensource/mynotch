import Foundation
import Testing
@testable import MyNotch

struct ClaudeCodeAdapterTests {
    private func parse(_ hook: [String: Any]) throws -> AgentMessage? {
        let body = try JSONSerialization.data(withJSONObject: ["session_id": "s1", "cwd": "/work/app"].merging(hook) { $1 })
        return ClaudeCodeAdapter.parse(body, host: AgentHost())
    }

    @Test func permissionRequestShowsEverythingBeingAsked() throws {
        let message = try parse([
            "hook_event_name": "PermissionRequest",
            "tool_name": "Bash",
            "tool_input": ["command": "make\nmake install", "description": "Build", "dangerouslyDisableSandbox": true],
        ])
        guard case let .approval(request) = message else { return #expect(Bool(false), "expected an approval") }
        #expect(request.detail == "make\nmake install\ndangerouslyDisableSandbox: true")
        #expect(request.summary == "make")
        #expect(request.project == "app")
    }

    @Test func hiddenCharactersAreMadeVisible() {
        let detail = ClaudeCodeAdapter.detail(tool: "Bash", input: ["command": "ls \u{202E}txt\u{200B}\u{1B}[2K"])
        #expect(detail == "ls ⟨U+202E⟩txt⟨U+200B⟩⟨U+001B⟩[2K")
    }

    @Test(arguments: ["AskUserQuestion", "ExitPlanMode"])
    func questionsAndPlansAreLeftToClaudeCode(tool: String) throws {
        let message = try parse(["hook_event_name": "PermissionRequest", "tool_name": tool])
        guard case let .event(event) = message else { return #expect(Bool(false), "expected an event") }
        #expect(event.kind == .waiting(action: "Waiting for your answer"))
    }

    @Test func finishedToolMatchesItsRequest() throws {
        let input: [String: Any] = ["command": "ls", "description": "List"]
        let asked = try parse(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": input])
        let finished = try parse(["hook_event_name": "PostToolUse", "tool_name": "Bash", "tool_input": input])
        guard case let .approval(request) = asked, case let .event(event) = finished else {
            return #expect(Bool(false))
        }
        #expect(event.kind == .toolFinished(fingerprint: request.fingerprint))
    }

    @Test func replyNeverAddsPermissionRules() throws {
        func decision(_ value: ApprovalDecision) throws -> [String: String] {
            let output = try JSONSerialization.jsonObject(with: ClaudeCodeAdapter.reply(value)) as? [String: [String: Any]]
            return output?["hookSpecificOutput"]?["decision"] as? [String: String] ?? [:]
        }
        #expect(try decision(.allow) == ["behavior": "allow"])
        #expect(try decision(.deny)["behavior"] == "deny")
        #expect(ClaudeCodeAdapter.reply(nil).isEmpty)
    }

    @Test func httpRequestWaitsForTheWholeBody() {
        let head = "POST /v1/events HTTP/1.1\r\nContent-Length: 4\r\nX-Agent-Pid: 42\r\nX-Tty: ??\r\n\r\n"
        #expect(HTTPRequest.parse(Data((head + "ab").utf8)) == .incomplete)
        guard case let .complete(request) = HTTPRequest.parse(Data((head + "abcd").utf8)) else {
            return #expect(Bool(false))
        }
        #expect(request.body == Data("abcd".utf8))
        #expect(request.host == AgentHost(pid: 42))
        #expect(HTTPRequest.parse(Data("POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n".utf8)) == .invalid)
    }

    @Test func onlyARealTerminalDeviceIsScripted() {
        #expect(SessionJumper.script(bundleID: "com.apple.Terminal", tty: "ttys004")?.contains("/dev/ttys004") == true)
        #expect(SessionJumper.script(bundleID: "com.apple.Terminal", tty: "ttys0\" & do shell script \"x") == nil)
        #expect(SessionJumper.script(bundleID: "com.anthropic.claudefordesktop", tty: "ttys004") == nil)
    }

    @Test func workingDisplayFollowsTheFrontWindowThenThePointer() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        let window = CGRect(x: 900, y: 100, width: 600, height: 400)
        #expect(WorkingDisplay.index(ofScreenFor: window, pointer: .zero, screens: screens) == 1)
        #expect(WorkingDisplay.index(ofScreenFor: nil, pointer: CGPoint(x: 1500, y: 10), screens: screens) == 1)
        #expect(WorkingDisplay.index(ofScreenFor: nil, pointer: CGPoint(x: -50, y: 10), screens: screens) == 0)
    }

    @Test func cardStaysSmallAndCentredUnderTheNotch() {
        let geometry = NotchGeometry(display: DisplayMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32, auxiliaryLeftWidth: 663, auxiliaryRightWidth: 663, menuBarHeight: 33
        ))
        let card = geometry.cardFrame(expanded: false)
        #expect(card.width == NotchGeometry.cardWidth)
        #expect(card.maxY == 982)
        #expect(card.midX == 756)
        #expect(card.height == 32 + NotchGeometry.cardBodyHeight)
        #expect(geometry.cardFrame(expanded: true).height > card.height)
    }
}
