export type Tab = "home" | "tray" | "agents" | "clipboard" | "teleprompter" | "voice" | "record" | "game";

export const TABS: { id: Tab; label: string }[] = [
  { id: "home", label: "Home" },
  { id: "tray", label: "Tray" },
  { id: "agents", label: "Agents" },
  { id: "clipboard", label: "Clipboard" },
  { id: "teleprompter", label: "Teleprompter" },
  { id: "voice", label: "Voice" },
  { id: "record", label: "Record" },
  { id: "game", label: "Game" },
];

export const TRACK = {
  title: "Paper Lanterns",
  artist: "Low Orbit",
  duration: 194,
  lineSeconds: 3.4,
};

export const LYRICS = [
  "We left the lights on in the hallway",
  "so the night would know the way back home",
  "paper lanterns drifting on the water",
  "every one a word we never said",
  "and if the city falls asleep without us",
  "let it dream of somewhere slow",
  "hold the light, hold the light",
  "we'll be gone before the morning knows",
];

export type FileKind = "image" | "video" | "audio" | "pdf";

export type DemoFile = { id: string; name: string; kind: FileKind };

export const DESKTOP_FILES: DemoFile[] = [
  { id: "shot", name: "Screenshot 2026-12-16.png", kind: "image" },
  { id: "invoice", name: "Invoice December.pdf", kind: "pdf" },
  { id: "interview", name: "Interview.mov", kind: "video" },
  { id: "memo", name: "Voice Memo.m4a", kind: "audio" },
];

export const FORMATS: Record<FileKind, string[]> = {
  image: ["JPG", "PNG", "HEIC", "TIFF", "PDF", "Remove BG", "Copy Text", "Compress"],
  audio: ["MP3", "WAV", "M4A", "FLAC", "AIFF", "OGG"],
  video: ["MP4", "MOV", "GIF", "M4A", "MP3", "WebM"],
  pdf: ["PNG", "JPG"],
};

export const APPROVAL = {
  agent: "Claude Code",
  tool: "Bash",
  project: "mynotch-web",
  command: "pnpm add gsap @gsap/react && pnpm build",
  more: [
    "pnpm add gsap @gsap/react && pnpm build",
    "",
    "# Claude wants to install two packages and run",
    "# a production build to check the new hero",
    "# animation compiles before committing.",
    "",
    "Working directory: ~/work/mynotch-web",
    "Session: landing page polish",
  ].join("\n"),
};

export const SESSIONS = [
  { project: "mynotch-web", state: "Working", color: "var(--color-notch-green)", action: "Edit src/components/Hero.tsx" },
  { project: "api-server", state: "Waiting", color: "var(--color-notch-orange)", action: "Needs your answer" },
  { project: "dotfiles", state: "Idle", color: "rgba(255,255,255,0.45)", action: "Finished 4m ago" },
];

export const USAGE = [
  { label: "Current session", value: 42 },
  { label: "This week", value: 74 },
  { label: "This week, Opus", value: 91 },
];

export const CLIPBOARD = [
  { kind: "text", text: "Ship the landing page before Friday, then write the release notes.", source: "Notes", age: "Just now" },
  { kind: "link", text: "https://lrclib.net", source: "Safari", age: "2m ago" },
  { kind: "text", text: "pnpm dlx shadcn@latest add accordion", source: "Terminal", age: "8m ago" },
  { kind: "image", text: "Screenshot 2026-12-16.png", source: "Finder", age: "21m ago" },
  { kind: "text", text: "Meeting moved to 15:30, same room.", source: "Messages", age: "1h ago" },
];

export const SCRIPT = [
  "Hi everyone, and thanks for joining.",
  "Today I want to show you mynotch,",
  "a small app that lives in the notch of your Mac.",
  "It shows what's playing, with lyrics,",
  "and lets you approve Claude Code",
  "without leaving the window you're in.",
  "Files go in the tray, and come back out",
  "whenever you need them.",
  "Let's take a closer look.",
];

export const VOICE_NOTES = [
  {
    title: "Ide landing page",
    time: "09:41",
    text: "Oke jadi untuk landing page, hero-nya pakai MacBook yang notch-nya kebuka pas di-scroll. Then the Try section should feel like the real app, jangan cuma video.",
  },
  { title: "Standup notes", time: "Yesterday", text: "Finished the tray drag and drop. Next up is the converter and the release build." },
  { title: "Grocery list", time: "Mon", text: "Kopi, susu oat, roti, telur." },
];

export const GAMES = ["Wordle", "Spelling Bee", "Dino", "Tetris", "Snake", "Flappy", "2048", "Minesweeper", "Pong"];

export const CALENDAR_EVENTS = [
  { title: "Design review", time: "10:00", color: "#0a84ff" },
  { title: "Lunch with Dina", time: "12:30", color: "#30d158" },
  { title: "Release sync", time: "15:30", color: "#ff9f0a" },
];
