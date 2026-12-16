"use client";

import { useEffect, useState } from "react";
import { AppWindow, Camera, Gamepad2, Image as ImageIcon, Link2, Mic, Monitor, Pause, Play, Search, SquareDashed } from "lucide-react";
import { ClaudeMark } from "./brand";
import { CLIPBOARD, GAMES, SCRIPT, SESSIONS, USAGE, VOICE_NOTES } from "./data";

export function AgentsTab() {
  return (
    <div className="flex h-full gap-3 py-3.5">
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        {SESSIONS.map((s) => (
          <div key={s.project} className="flex h-[30px] items-center gap-2.5 rounded-[8px] bg-white/[0.07] px-2.5 text-[12px]">
            <span className="size-2 shrink-0 rounded-full" style={{ background: s.color }} />
            <ClaudeMark size={13} />
            <span className="w-[150px] truncate font-semibold text-white">{s.project}</span>
            <span className="w-[80px] font-medium" style={{ color: s.color }}>
              {s.state}
            </span>
            <span className="truncate font-mono text-[11px] text-white/60">{s.action}</span>
          </div>
        ))}
      </div>
      <div className="flex w-[240px] shrink-0 flex-col gap-2 rounded-[10px] bg-white/[0.07] p-3">
        <span className="text-[12px] font-semibold text-white">Plan usage</span>
        {USAGE.map((u) => {
          const color = u.value >= 90 ? "var(--color-notch-red)" : u.value >= 70 ? "var(--color-notch-orange)" : "var(--color-notch-green)";
          return (
            <div key={u.label} className="space-y-1">
              <div className="flex justify-between text-[10px] text-white/60">
                <span>{u.label}</span>
                <span className="tabular-nums">{u.value}%</span>
              </div>
              <div className="h-[5px] overflow-hidden rounded-full bg-white/10">
                <div className="h-full rounded-full" style={{ width: `${u.value}%`, background: color }} />
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}

export function ClipboardTab() {
  const [copied, setCopied] = useState<number | null>(null);
  return (
    <div className="flex h-full flex-col gap-2.5 py-3">
      <div className="flex items-center justify-between">
        <div className="flex h-[26px] w-[260px] items-center gap-1.5 rounded-full bg-white/[0.08] px-2.5 text-[11px] text-white/40">
          <Search size={12} /> Search
        </div>
        <span className="flex h-[26px] items-center rounded-full bg-white/10 px-3 text-[11px] font-medium text-white/80">Clear Clipboard History</span>
      </div>
      <div className="flex min-h-0 flex-1 gap-2">
        {CLIPBOARD.map((c, i) => (
          <button
            type="button"
            key={i}
            onClick={() => setCopied(i)}
            className="flex w-[150px] shrink-0 flex-col justify-between rounded-[10px] bg-white/[0.08] p-[9px] text-left transition-colors hover:bg-white/[0.14]"
          >
            {c.kind === "image" ? (
              <span className="grid h-12 place-items-center rounded-[6px] bg-gradient-to-br from-[#4f8cff] to-[#7c5cff]">
                <ImageIcon size={18} className="text-white/90" />
              </span>
            ) : (
              <span className={`line-clamp-4 text-[11px] leading-snug ${c.kind === "link" ? "text-[var(--color-notch-blue)]" : "text-white/85"}`}>
                {c.kind === "link" && <Link2 size={11} className="mr-1 inline" />}
                {c.text}
              </span>
            )}
            <span className="text-[10px] text-white/45">{copied === i ? "Copied" : `${c.source} · ${c.age}`}</span>
          </button>
        ))}
      </div>
    </div>
  );
}

export function TeleprompterTab() {
  const [playing, setPlaying] = useState(true);
  const [line, setLine] = useState(1);
  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => setLine((l) => (l + 1) % SCRIPT.length), 1600);
    return () => clearInterval(id);
  }, [playing]);
  return (
    <div className="flex h-full items-center gap-4 py-3">
      <div className="relative h-full flex-1 overflow-hidden">
        {SCRIPT.map((text, i) => {
          const offset = i - line;
          if (Math.abs(offset) > 2) return null;
          return (
            <p
              key={i}
              className="absolute inset-x-0 text-center text-[17px] font-semibold text-white"
              style={{
                top: `calc(50% - 12px + ${offset * 26}px)`,
                opacity: offset === 0 ? 1 : 0.3,
                transition: "top 500ms ease, opacity 500ms ease",
              }}
            >
              {text}
            </p>
          );
        })}
      </div>
      <div className="flex w-[120px] flex-col items-center gap-2">
        <button
          type="button"
          onClick={() => setPlaying((p) => !p)}
          aria-label={playing ? "Pause script" : "Play script"}
          className="grid size-9 place-items-center rounded-full bg-white/[0.12] text-white"
        >
          {playing ? <Pause size={14} fill="currentColor" /> : <Play size={14} fill="currentColor" />}
        </button>
        <span className="text-[11px] text-white/55 tabular-nums">140 wpm</span>
        <span className="text-[10px] text-white/40">⌃⌥Space</span>
      </div>
    </div>
  );
}

export function VoiceTab() {
  const [selected, setSelected] = useState(0);
  const [lang, setLang] = useState<"ID" | "EN">("ID");
  const note = VOICE_NOTES[selected];
  return (
    <div className="flex h-full gap-3 py-3">
      <div className="flex w-[190px] shrink-0 flex-col gap-1">
        <div className="flex items-center gap-1.5">
          <span className="flex h-[26px] flex-1 items-center justify-center gap-1 rounded-full bg-white/[0.14] text-[11px] font-semibold text-white">
            <Mic size={11} /> Record
          </span>
          <span className="flex h-[26px] rounded-full bg-white/[0.07] p-0.5">
            {(["ID", "EN"] as const).map((l) => (
              <button
                type="button"
                key={l}
                onClick={() => setLang(l)}
                className="w-7 rounded-full text-[10px] font-semibold"
                style={{ background: lang === l ? "rgba(255,255,255,0.2)" : "transparent", color: lang === l ? "#fff" : "rgba(255,255,255,0.5)" }}
              >
                {l}
              </button>
            ))}
          </span>
        </div>
        {VOICE_NOTES.map((n, i) => (
          <button
            type="button"
            key={n.title}
            onClick={() => setSelected(i)}
            className="flex h-6 items-center justify-between rounded-[6px] px-2 text-[12px]"
            style={{ background: i === selected ? "rgba(255,255,255,0.14)" : "transparent" }}
          >
            <span className="truncate text-white">{n.title}</span>
            <span className="text-[10px] text-white/45">{n.time}</span>
          </button>
        ))}
      </div>
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <div className="flex-1 overflow-hidden rounded-[10px] bg-white/[0.07] p-2.5 text-[13px] leading-snug text-white/90">{note.text}</div>
        <div className="flex h-[22px] items-center gap-2 text-[10px] text-white/45">
          <span>Whisper · on this Mac</span>
          <span className="ml-auto">.txt</span>
          <span>.m4a</span>
        </div>
      </div>
    </div>
  );
}

export function RecordTab() {
  const [source, setSource] = useState("Screen");
  const sources = [
    { label: "Screen", Icon: Monitor },
    { label: "Window", Icon: AppWindow },
    { label: "Area", Icon: SquareDashed },
  ];
  return (
    <div className="flex h-full items-center justify-center gap-3 py-3">
      {sources.map(({ label, Icon }) => (
        <button
          type="button"
          key={label}
          onClick={() => setSource(label)}
          className="flex h-[96px] w-[120px] flex-col items-center justify-center gap-2 rounded-[14px] text-[12px] font-medium"
          style={{ background: source === label ? "rgba(255,255,255,0.14)" : "rgba(255,255,255,0.06)", color: source === label ? "#fff" : "rgba(255,255,255,0.7)" }}
        >
          <Icon size={26} strokeWidth={1.5} />
          {label}
        </button>
      ))}
      <div className="flex w-[160px] flex-col items-center gap-2">
        <span className="flex items-center gap-1.5 text-[11px] text-white/60">
          <Camera size={12} /> Camera bubble on
        </span>
        <span className="flex h-[30px] items-center gap-1.5 rounded-full bg-[rgba(255,69,58,0.75)] px-4 text-[12px] font-semibold text-white">
          <span className="size-2 rounded-full bg-white" /> Record {source}
        </span>
      </div>
    </div>
  );
}

export function GameTab() {
  return (
    <div className="grid h-full grid-cols-5 content-center gap-2 py-3">
      {GAMES.map((g, i) => (
        <span
          key={g}
          className="flex h-[54px] flex-col items-center justify-center gap-1 rounded-[10px] bg-white/[0.07] text-[11px] font-medium text-white/80"
        >
          <Gamepad2 size={16} strokeWidth={1.6} style={{ color: `hsl(${(i * 40) % 360} 80% 65%)` }} />
          {g}
        </span>
      ))}
    </div>
  );
}
