"use client";

import { useEffect, useState } from "react";
import {
  CalendarCheck,
  Folder,
  Globe,
  Pause,
  Play,
  Plus,
  RotateCcw,
  SkipBack,
  SkipForward,
  SquareTerminal,
  Webcam,
} from "lucide-react";
import { AppleMusicTile, SpotifyTile } from "./brand";
import { CALENDAR_EVENTS, LYRICS, TRACK } from "./data";
import { Artwork, formatTime, lyricIndex } from "./parts";
import type { NotchDemo } from "./useNotchDemo";

const COLUMNS = [26.1, 14.3, 8, 14.3, 13.1, 14.3];

export function HomeTab({ demo }: { demo: NotchDemo }) {
  const total = COLUMNS.reduce((a, b) => a + b, 0);
  const columns = [
    <Player key="player" demo={demo} />,
    <CalendarWidget key="cal" />,
    <Bookmarks key="bm" />,
    <Notes key="notes" />,
    <TimerWidget key="timer" />,
    <Mirror key="mirror" />,
  ];
  return (
    <div className="flex h-full py-3.5">
      {columns.map((col, i) => (
        <div
          key={i}
          className={`h-full min-w-0 ${i > 0 ? "border-l border-white/10" : ""}`}
          style={{ width: `${(COLUMNS[i] / total) * 100}%` }}
        >
          {col}
        </div>
      ))}
    </div>
  );
}

function Player({ demo }: { demo: NotchDemo }) {
  const { playing, time, actions } = demo;
  const line = LYRICS[lyricIndex(time)];
  return (
    <div className="flex h-full flex-col justify-center gap-1.5 px-3 pl-0">
      <div className="flex items-center gap-2.5">
        <div className="relative">
          <Artwork size={52} radius={8} />
          <SpotifyTile size={18} className="absolute -right-1 -bottom-1 ring-2 ring-black" />
        </div>
        <div className="min-w-0 space-y-0.5">
          <div className="truncate text-[12px] font-semibold text-white">{TRACK.title}</div>
          <div className="truncate text-[11px] text-white/55">{TRACK.artist}</div>
          <div className="truncate text-[11px] text-[#ff9f6b]">{line}</div>
        </div>
      </div>
      <div className="flex h-3.5 items-center gap-1.5 font-mono text-[9px] tabular-nums text-white/55">
        <span>{formatTime(time)}</span>
        <button
          type="button"
          aria-label="Seek"
          className="relative h-1 flex-1 cursor-pointer rounded-full bg-white/[0.18]"
          onClick={(e) => {
            const r = e.currentTarget.getBoundingClientRect();
            actions.seek((e.clientX - r.left) / r.width);
          }}
        >
          <span className="absolute inset-y-0 left-0 rounded-full bg-white" style={{ width: `${(time / TRACK.duration) * 100}%` }} />
        </button>
        <span>{formatTime(TRACK.duration)}</span>
      </div>
      <div className="flex items-center justify-center gap-3.5 text-white">
        <button type="button" aria-label="Previous" className="grid h-6 w-8 place-items-center" onClick={() => actions.skip(-10)}>
          <SkipBack size={13} fill="currentColor" />
        </button>
        <button type="button" aria-label={playing ? "Pause" : "Play"} className="grid h-6 w-8 place-items-center" onClick={actions.togglePlay}>
          {playing ? <Pause size={18} fill="currentColor" /> : <Play size={18} fill="currentColor" />}
        </button>
        <button type="button" aria-label="Next" className="grid h-6 w-8 place-items-center" onClick={() => actions.skip(10)}>
          <SkipForward size={13} fill="currentColor" />
        </button>
      </div>
    </div>
  );
}

function CalendarWidget() {
  const days = [
    { wd: "T", d: 15 },
    { wd: "W", d: 16, today: true },
    { wd: "T", d: 17 },
  ];
  const [selected, setSelected] = useState(16);
  const events = selected === 16 ? CALENDAR_EVENTS : selected === 15 ? CALENDAR_EVENTS.slice(0, 1) : [];
  return (
    <div className="flex h-full flex-col gap-2 px-2.5">
      <div className="flex items-center justify-between">
        <span className="text-[17px] font-bold text-white">Dec</span>
        <div className="flex gap-0.5">
          {days.map((day) => {
            const isSel = day.d === selected;
            return (
              <button
                type="button"
                key={day.d}
                onClick={() => setSelected(day.d)}
                className="flex h-8 w-7 flex-col items-center justify-center rounded-[8px]"
                style={{
                  background: isSel ? (day.today ? "var(--color-notch-red)" : "rgba(255,255,255,0.28)") : "transparent",
                  color: isSel ? "#fff" : day.today ? "var(--color-notch-red)" : "rgba(255,255,255,0.5)",
                }}
              >
                <span className="text-[9px] font-medium leading-none">{day.wd}</span>
                <span className="text-[13px] font-semibold leading-tight">{day.d}</span>
              </button>
            );
          })}
        </div>
      </div>
      {events.length ? (
        <div className="space-y-1.5">
          {events.map((e) => (
            <div key={e.title} className="flex items-center gap-1.5">
              <span className="h-6 w-[3px] shrink-0 rounded-full" style={{ background: e.color }} />
              <div className="min-w-0">
                <div className="truncate text-[11px] font-semibold leading-tight text-white">{e.title}</div>
                <div className="text-[10px] leading-tight text-white/55">{e.time}</div>
              </div>
            </div>
          ))}
        </div>
      ) : (
        <div className="flex flex-1 flex-col items-center justify-center gap-1 text-white/55">
          <CalendarCheck size={20} strokeWidth={1.6} />
          <span className="text-[11px]">No events</span>
        </div>
      )}
    </div>
  );
}

function Bookmarks() {
  const items = [
    { Icon: Folder, bg: "#1e6fe0", label: "Projects" },
    { Icon: SquareTerminal, bg: "#2b2b2f", label: "Terminal" },
    { Icon: Globe, bg: "#0a84ff", label: "Docs" },
  ];
  return (
    <div className="grid h-full grid-cols-2 content-center justify-items-center gap-1.5 px-2">
      {items.map(({ Icon, bg, label }) => (
        <span key={label} title={label} className="grid size-7 place-items-center rounded-[7px]" style={{ background: bg }}>
          <Icon size={15} className="text-white" />
        </span>
      ))}
      <AppleMusicTile size={28} />
      <span className="grid size-7 place-items-center rounded-[8px] bg-white/10 text-white/70">
        <Plus size={14} />
      </span>
    </div>
  );
}

function Notes() {
  const [text, setText] = useState("Ship the landing page\n• hero scroll\n• try section\n• features bento");
  return (
    <div className="h-full px-2.5">
      <textarea
        aria-label="Notes"
        value={text}
        onChange={(e) => setText(e.target.value)}
        placeholder="Notes"
        className="h-full w-full resize-none rounded-[10px] bg-white/[0.07] p-2 text-[11px] leading-snug text-white outline-none placeholder:text-white/30"
      />
    </div>
  );
}

function TimerWidget() {
  const FOCUS = 25 * 60;
  const [left, setLeft] = useState(FOCUS);
  const [running, setRunning] = useState(false);
  useEffect(() => {
    if (!running) return;
    const id = setInterval(() => setLeft((l) => (l > 0 ? l - 1 : 0)), 1000);
    return () => clearInterval(id);
  }, [running]);
  const mm = String(Math.floor(left / 60)).padStart(2, "0");
  const ss = String(left % 60).padStart(2, "0");
  return (
    <div className="flex h-full flex-col items-center justify-center gap-1.5 px-2.5">
      <span className="text-[11px] font-semibold text-white/55">Focus</span>
      <span className="text-[34px] leading-none font-semibold tabular-nums text-white" style={{ fontFamily: "ui-rounded, -apple-system, var(--font-inter), sans-serif" }}>
        {mm}:{ss}
      </span>
      <span className="h-1 w-full overflow-hidden rounded-full bg-white/15">
        <span className="block h-full bg-[var(--color-notch-orange)]" style={{ width: `${(1 - left / FOCUS) * 100}%` }} />
      </span>
      <div className="flex items-center gap-2">
        <button type="button" aria-label="Reset" onClick={() => { setRunning(false); setLeft(FOCUS); }} className="grid size-[26px] place-items-center rounded-full bg-white/[0.12] text-white">
          <RotateCcw size={11} strokeWidth={2.6} />
        </button>
        <button type="button" aria-label={running ? "Pause timer" : "Start timer"} onClick={() => setRunning((r) => !r)} className="grid size-8 place-items-center rounded-full bg-white/[0.12] text-white">
          {running ? <Pause size={13} fill="currentColor" /> : <Play size={13} fill="currentColor" />}
        </button>
        <button type="button" aria-label="Skip" onClick={() => setLeft(0)} className="grid size-[26px] place-items-center rounded-full bg-white/[0.12] text-white">
          <SkipForward size={11} fill="currentColor" />
        </button>
      </div>
    </div>
  );
}

function Mirror() {
  return (
    <div className="h-full px-2.5 pr-0">
      <div className="flex h-full flex-col items-center justify-center gap-1.5 rounded-[12px] bg-white/[0.07] text-white/60">
        <Webcam size={26} strokeWidth={1.5} />
        <span className="text-[11px]">Mirror</span>
      </div>
    </div>
  );
}
