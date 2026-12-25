# Local agent protocol

mynotch listens for coding agents on a Unix domain socket:

```
~/Library/Application Support/mynotch/agent.sock
```

It speaks HTTP/1.1, one request per connection. Every request is a `POST` with a `Content-Length` and a JSON body of at most 8 MB. The socket and its folder are readable by your user only, and nothing listens on the network.

If mynotch is not running the connection fails. An agent must then behave as if mynotch did not exist.

## Optional headers

They let a click in the Agents tab jump back to the session.

| Header | Value |
| --- | --- |
| `X-Bundle-Id` | Bundle identifier of the terminal or app hosting the agent (`$__CFBundleIdentifier`) |
| `X-Term-Program` | `$TERM_PROGRAM` |
| `X-Agent-Pid` | Process id of the agent. The session is removed when this process exits |
| `X-Tty` | Terminal device such as `ttys004`, used to select the tab in Terminal and iTerm2 |

## `POST /v1/events`: report status

```json
{ "agent": "My Agent", "session": "abc", "cwd": "/path/to/project", "state": "working", "action": "Running tests" }
```

| Field | Required | Meaning |
| --- | --- | --- |
| `agent` | yes | Display name |
| `session` | yes | Stable id, unique per agent |
| `state` | yes | `working`, `waiting` (needs the user), `idle` or `ended` |
| `cwd` | no | Project folder. Its last component is shown as the project name |
| `action` | no | What the agent is doing |

The reply is `200` with an empty body, or `400` if the JSON does not match.

## `POST /v1/approvals`: ask the user

```json
{ "agent": "My Agent", "session": "abc", "cwd": "/path/to/project", "tool": "Shell", "command": "rm -rf build" }
```

All fields except `cwd` are required. `command` is shown in full on the approval card.

The connection stays open until there is an answer:

| Reply body | Meaning |
| --- | --- |
| `{"decision":"allow"}` | The user chose Allow once |
| `{"decision":"deny"}` | The user chose Deny |
| empty | No decision. Ask the user yourself |

- Treat anything other than an explicit `allow` as not approved, including errors and timeouts.
- Choose your own timeout. Closing the connection removes the card.
- Show your own prompt while you wait if you can, and close the connection once the user answers it.

Example:

```bash
curl -sf --max-time 600 --unix-socket "$HOME/Library/Application Support/mynotch/agent.sock" --data-binary '{"agent":"My Agent","session":"abc","tool":"Shell","command":"make deploy"}' http://mynotch/v1/approvals
```

## `POST /v1/claude-code`: Claude Code hooks

The body is the hook input exactly as Claude Code writes it to standard input, and the reply is the hook output to print. Settings → Agents installs these hooks into `~/.claude/settings.json`:

`SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Notification`, `Stop`, `StopFailure` and `PermissionRequest`.

Each one runs the same `curl` command, ending in `|| true`, so a closed app changes nothing.

How approvals behave, checked with Claude Code 2.1.330:

- The `PermissionRequest` hook runs alongside Claude Code's own prompt, and the first answer wins.
- Answering in the terminal ends the hook, which removes the card.
- With no output from the hook, the normal prompt simply stays.
- The card waits at most 10 minutes.
- `AskUserQuestion` and `ExitPlanMode` never get a card, because Allow and Deny cannot answer them.
- mynotch returns only `allow` or `deny`. It never sends `updatedInput` or `updatedPermissions`.

## `POST /v1/codex`: Codex hooks

Same body and reply as Claude Code, whose hook format Codex shares. Installed into `~/.codex/hooks.json`: `SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Stop`, `Interrupt` and `PermissionRequest`.

Codex runs the `PermissionRequest` hook before it shows its own prompt. The hook therefore gives up after 60 seconds, and the session is then listed as waiting for you.

## `POST /v1/antigravity`: Antigravity hooks

Installed under the `mynotch` name in `~/.gemini/config/hooks.json`: `SessionStart`, `PreInvocation`, `PreToolUse`, `PostToolUse` and `Stop`. The reply is always empty. The installed command prints `{}`, except for `PreToolUse`, where it prints nothing so that it never takes part in a permission decision. Subagents are listed under their root conversation.

## `POST /v1/gemini-cli`: Gemini CLI hooks

Installed into `~/.gemini/settings.json`: `SessionStart`, `SessionEnd`, `BeforeAgent`, `AfterAgent`, `BeforeTool`, `AfterTool` and `Notification`. The reply is always empty and the installed command prints `{}`.

## OpenCode

The plugin in `~/.config/opencode/plugins/mynotch.js` uses `/v1/events` and `/v1/approvals`. The card and OpenCode's own prompt are shown together, and the first answer wins.
