"use client";

import { useEffect, useState } from "react";
import { FileAudio, FileText, FileVideo, Image as ImageIcon } from "lucide-react";
import { LYRICS, TRACK, type DemoFile } from "./data";

export function Artwork({ size, radius }: { size: number; radius: number }) {
  return (
    <span
      aria-hidden
      className="relative block shrink-0 overflow-hidden"
      style={{
        width: size,
        height: size,
        borderRadius: radius,
        background: "radial-gradient(120% 90% at 20% 10%, #ffb36b 0%, #ff6a3d 35%, #6b2fd6 75%, #1d1145 100%)",
      }}
    >
      <span
        className="absolute rounded-full"
        style={{ width: size * 0.22, height: size * 0.28, left: "58%", top: "38%", background: "#ffe3a3", boxShadow: "0 0 12px #ffcc70" }}
      />
      <span
        className="absolute rounded-full"
        style={{ width: size * 0.14, height: size * 0.18, left: "30%", top: "60%", background: "#ffd38a", opacity: 0.8 }}
      />
    </span>
  );
}

export function Wave({ playing, bars = 5 }: { playing: boolean; bars?: number }) {
  const [levels, setLevels] = useState(() => Array.from({ length: bars }, () => 0.3));
  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => {
      setLevels((prev) => prev.map((_, i) => Math.min(1, Math.max(0.08, 0.25 + Math.random() * (i === 1 || i === 2 ? 0.8 : 0.55)))));
    }, 120);
    return () => clearInterval(id);
  }, [playing]);
  return (
    <span className="flex h-4 items-center gap-[2px]" aria-hidden>
      {levels.map((l, i) => (
        <span
          key={i}
          className="w-[2.5px] rounded-full bg-white"
          style={{ height: playing ? 3 + 13 * l : 3, transition: "height 120ms linear" }}
        />
      ))}
    </span>
  );
}

export function lyricIndex(time: number) {
  return Math.floor(time / TRACK.lineSeconds) % LYRICS.length;
}

export function RollingLyrics({ time }: { time: number }) {
  const current = lyricIndex(time);
  return (
    <div className="relative h-[54px] overflow-hidden px-4" aria-live="off">
      {[-1, 0, 1].map((slot) => {
        const index = (current + slot + LYRICS.length) % LYRICS.length;
        const isCurrent = slot === 0;
        return (
          <div
            key={index}
            className="absolute inset-x-4 truncate text-center text-[12px] font-semibold leading-4 text-white"
            style={{
              top: 3 + (slot + 1) * 16,
              opacity: isCurrent ? 1 : 0.35,
              transform: `scale(${isCurrent ? 1 : 0.84})`,
              filter: isCurrent ? "none" : "blur(0.5px)",
              transition: "top 500ms cubic-bezier(.3,1.1,.5,1), opacity 500ms, transform 500ms, filter 500ms",
            }}
          >
            {LYRICS[index]}
          </div>
        );
      })}
    </div>
  );
}

const KIND_STYLE: Record<DemoFile["kind"], { bg: string; Icon: typeof FileText }> = {
  image: { bg: "linear-gradient(160deg,#4f8cff,#7c5cff)", Icon: ImageIcon },
  pdf: { bg: "linear-gradient(160deg,#ff5f57,#d83a34)", Icon: FileText },
  video: { bg: "linear-gradient(160deg,#30d158,#0e9f6e)", Icon: FileVideo },
  audio: { bg: "linear-gradient(160deg,#ff9f0a,#ff6a3d)", Icon: FileAudio },
};

export function FileThumb({ file, size = 60 }: { file: DemoFile; size?: number }) {
  const { bg, Icon } = KIND_STYLE[file.kind];
  return (
    <span
      className="grid shrink-0 place-items-center rounded-[8px] shadow-[0_4px_12px_rgba(0,0,0,0.35)]"
      style={{ width: size * 0.78, height: size, background: bg }}
    >
      <Icon size={size * 0.36} strokeWidth={1.6} className="text-white/90" />
    </span>
  );
}

export function formatTime(seconds: number) {
  const s = Math.max(0, Math.floor(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

export function ShortcutHint({ k }: { k: string }) {
  return <span className="ml-1.5 text-[11px] font-medium opacity-60">⌃⌥{k}</span>;
}
