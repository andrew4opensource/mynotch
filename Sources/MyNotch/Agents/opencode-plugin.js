import { execFileSync } from "node:child_process"
import { request } from "node:http"
import { homedir } from "node:os"
import { join } from "node:path"

const socketPath = join(homedir(), "Library/Application Support/mynotch/agent.sock")

function terminal() {
  try {
    const tty = execFileSync("/bin/ps", ["-o", "tty=", "-p", String(process.pid)], { encoding: "utf8" })
    return tty.trim()
  } catch {
    return ""
  }
}

const headers = {
  "Content-Type": "application/json",
  "X-Bundle-Id": process.env.__CFBundleIdentifier ?? "",
  "X-Term-Program": process.env.TERM_PROGRAM ?? "",
  "X-Agent-Pid": String(process.pid),
  "X-Tty": terminal(),
}

// Resolves to an empty string on any failure, so OpenCode behaves normally whenever mynotch is not running.
function post(path, payload, options) {
  return new Promise((resolve) => {
    try {
      const body = Buffer.from(JSON.stringify(payload))
      const call = request(
        { socketPath, path, method: "POST", headers: { ...headers, "Content-Length": body.length }, ...options },
        (response) => {
          let text = ""
          response.setEncoding("utf8")
          response.on("data", (chunk) => (text += chunk))
          response.on("end", () => resolve(response.statusCode === 200 ? text : ""))
          response.on("error", () => resolve(""))
        },
      )
      call.on("timeout", () => call.destroy(new Error("timeout")))
      call.on("error", () => resolve(""))
      call.end(body)
    } catch {
      resolve("")
    }
  })
}

const fileVerbs = { read: "Reading", write: "Writing", edit: "Editing" }

function describe(tool, args) {
  if (typeof args?.command === "string") return args.command.split("\n")[0].slice(0, 120)
  if (fileVerbs[tool] && typeof args?.filePath === "string") return `${fileVerbs[tool]} ${args.filePath.split("/").pop()}`
  if (typeof args?.pattern === "string") return `Searching ${args.pattern}`.slice(0, 120)
  if (typeof args?.url === "string") return `Fetching ${args.url}`.slice(0, 120)
  return tool
}

function describeRequest(permission, args) {
  const { command, ...rest } = args ?? {}
  const lines = []
  if (typeof command === "string") lines.push(command)
  for (const pattern of permission.patterns ?? []) if (pattern !== command) lines.push(pattern)
  for (const [key, value] of Object.entries({ ...permission.metadata, ...rest })) {
    lines.push(`${key}: ${typeof value === "string" ? value : JSON.stringify(value)}`)
  }
  return lines.join("\n")
}

export const MynotchPlugin = async ({ client, directory }) => {
  const parents = new Map()
  const toolArgs = new Map()
  const pending = new Map()
  let queue = Promise.resolve()

  const rootOf = (id) => {
    while (parents.has(id)) id = parents.get(id)
    return id
  }
  const identity = (sessionID) => ({ agent: "OpenCode", session: rootOf(sessionID), cwd: directory })
  const report = (sessionID, state, action = "") => {
    const event = { ...identity(sessionID), state, action }
    queue = queue.then(() => post("/v1/events", event, { timeout: 2000 }))
  }

  const ask = async (permission) => {
    const controller = new AbortController()
    pending.set(permission.id, controller)
    await queue
    if (controller.signal.aborted) return
    const reply = await post(
      "/v1/approvals",
      {
        ...identity(permission.sessionID),
        tool: permission.permission,
        command: describeRequest(permission, toolArgs.get(permission.tool?.callID)),
      },
      { signal: controller.signal },
    )
    if (!pending.delete(permission.id) || !reply) return
    const { decision } = JSON.parse(reply)
    if (decision !== "allow" && decision !== "deny") return
    await client.postSessionIdPermissionsPermissionId({
      path: { id: permission.sessionID, permissionID: permission.id },
      body: { response: decision === "allow" ? "once" : "reject" },
    })
  }

  return {
    event: async ({ event }) => {
      const info = event.properties
      switch (event.type) {
        case "session.created":
          if (info.info?.parentID) parents.set(info.info.id, info.info.parentID)
          break
        case "session.status":
          if (info.status.type === "busy") report(info.sessionID, "working", "Thinking")
          else if (info.status.type === "retry") report(info.sessionID, "working", "Retrying")
          else if (!parents.has(info.sessionID)) report(info.sessionID, "idle")
          break
        case "session.deleted": {
          const id = info.sessionID ?? info.info?.id
          if (!parents.delete(id)) report(id, "ended")
          break
        }
        case "permission.asked":
          ask(info).catch(() => {})
          break
        case "permission.replied": {
          const controller = pending.get(info.requestID)
          pending.delete(info.requestID)
          controller?.abort()
          report(info.sessionID, "working", "Thinking")
          break
        }
        case "question.asked":
          report(info.sessionID, "waiting", "Waiting for your answer")
          break
        case "question.replied":
        case "question.rejected":
          report(info.sessionID, "working", "Thinking")
          break
      }
    },
    "tool.execute.before": async ({ tool, sessionID, callID }, { args }) => {
      toolArgs.set(callID, args)
      report(sessionID, "working", describe(tool, args))
    },
    "tool.execute.after": async ({ callID }) => {
      toolArgs.delete(callID)
    },
  }
}
