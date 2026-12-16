"use client";

import type { DragEvent, ReactNode } from "react";
import {
  BatteryFull,
  CircleDot,
  ClipboardList,
  Folder,
  Gamepad2,
  Hand,
  House,
  Inbox,
  Mic,
  Settings,
  Sparkles,
  TextAlignCenter,
  X,
} from "lucide-react";
import { ClaudeTile } from "./brand";
import { APPROVAL, TABS, type Tab } from "./data";
import { HomeTab } from "./HomeTab";
import { NotchShell } from "./NotchShell";
import { AgentsTab, ClipboardTab, GameTab, RecordTab, TeleprompterTab, VoiceTab } from "./OtherTabs";
import { Artwork, RollingLyrics, ShortcutHint, Wave } from "./parts";
import { DRAG_TYPE, fileFromDrag, TrayTab } from "./TrayTab";
import type { NotchDemo } from "./useNotchDemo";

export const CLOSED = { w: 185, h: 32 };
const OPEN = { w: 1000, h: CLOSED.h + 158 };
const CARD = { w: 460, h: CLOSED.h + 168, expandedH: CLOSED.h + 300 };
const EAR = 40;
const LYRICS_W = 380;
const LYRICS_H = 54;

const TAB_ICONS: Record<Tab, typeof House> = {
  home: House,
  tray: Inbox,
  agents: Sparkles,
  clipboard: ClipboardList,
  teleprompter: TextAlignCenter,
  voice: Mic,
  record: CircleDot,
  game: Gamepad2,
};

function frameFor(demo: NotchDemo, showLyrics: boolean) {
  if (demo.display === "card") {
    return { w: CARD.w, h: demo.approval?.expanded ? CARD.expandedH : CARD.h, top: 14, bottom: 26 };
  }
  if (demo.display === "open") return { w: OPEN.w, h: OPEN.h, top: 14, bottom: 30 };
  if (demo.activity === "none") return { w: CLOSED.w, h: CLOSED.h, top: 6, bottom: 10 };
  const w = CLOSED.w + EAR * 2;
  if (demo.activity === "music" && showLyrics) return { w: Math.max(LYRICS_W, w), h: CLOSED.h + LYRICS_H, top: 6, bottom: 14 };
  return { w, h: CLOSED.h, top: 6, bottom: 10 };
}

export function Notch({
  demo,
  interactive = true,
  showLyrics = true,
}: {
  demo: NotchDemo;
  interactive?: boolean;
  showLyrics?: boolean;
}) {
  const frame = frameFor(demo, showLyrics);
  const { actions } = demo;

  const dragHandlers = interactive
    ? {
        onDragEnter: (e: DragEvent) => {
          if (e.dataTransfer.types.includes(DRAG_TYPE) && demo.display !== "card") actions.dragOverNotch();
        },
        onDragOver: (e: DragEvent) => {
          if (e.dataTransfer.types.includes(DRAG_TYPE)) e.preventDefault();
        },
        onDrop: (e: DragEvent) => {
          e.preventDefault();
          const file = fileFromDrag(e);
          if (file) actions.dropFile("shelf", file);
        },
      }
    : {};

  return (
    <NotchShell
      width={frame.w}
      height={frame.h}
      top={frame.top}
      bottom={frame.bottom}
      className="mx-auto"
      onMouseEnter={interactive ? () => { actions.unpin(); actions.hoverEnter(); } : undefined}
      onMouseLeave={interactive ? actions.hoverLeave : undefined}
      {...dragHandlers}
    >
      {demo.display === "card" ? (
        <ApprovalCard demo={demo} />
      ) : demo.display === "open" ? (
        <OpenPanel demo={demo} />
      ) : (
        <ClosedActivity demo={demo} showLyrics={showLyrics} />
      )}
    </NotchShell>
  );
}

function FadeIn({ children, k }: { children: ReactNode; k: string }) {
  return (
    <div key={k} className="h-full origin-top animate-in duration-300 fade-in-0 zoom-in-[0.96]">
      {children}
    </div>
  );
}

function ClosedActivity({ demo, showLyrics }: { demo: NotchDemo; showLyrics: boolean }) {
  const { activity, playing, time, convert } = demo;
  if (activity === "none") return null;
  let left: ReactNode = null;
  let right: ReactNode = null;
  if (activity === "music") {
    left = <Artwork size={22} radius={5} />;
    right = <Wave playing={playing} />;
  } else if (activity === "agent") {
    left = <ClaudeTile size={18} />;
    right = (
      <span className="flex items-center gap-[3px] text-[11px] font-semibold text-[var(--color-notch-green)]">
        <Sparkles size={12} style={{ animation: "notch-pulse 1.2s ease-in-out infinite" }} />1
      </span>
    );
  } else if (activity === "conversion") {
    left = <Settings size={16} className="text-[var(--color-notch-orange)]" style={{ animation: "notch-spin 1.4s linear infinite" }} />;
    right = <span className="text-[11px] font-semibold tabular-nums text-[var(--color-notch-orange)]">{Math.round((convert?.progress ?? 0) * 100)}%</span>;
  }
  return (
    <FadeIn k={activity}>
      <div className="flex h-8 items-center">
        <span className="grid h-full w-10 place-items-center">{left}</span>
        <span className="flex-1" />
        <span className="grid h-full w-10 place-items-center">{right}</span>
      </div>
      {activity === "music" && showLyrics && <RollingLyrics time={time} />}
    </FadeIn>
  );
}

function OpenPanel({ demo }: { demo: NotchDemo }) {
  const { tab, actions } = demo;
  return (
    <FadeIn k="open">
      <div className="flex h-full flex-col px-[14px]">
        <div className="flex h-8 shrink-0 items-center gap-1.5 pt-1">
          <div role="tablist" aria-label="mynotch tabs" className="flex items-center gap-0.5">
            {TABS.map(({ id, label }) => {
              const Icon = TAB_ICONS[id];
              const active = id === tab;
              return (
                <button
                  type="button"
                  role="tab"
                  key={id}
                  aria-selected={active}
                  aria-label={label}
                  title={label}
                  onClick={() => actions.selectTab(id)}
                  className="grid h-[26px] w-[38px] place-items-center rounded-full transition-colors"
                  style={{ background: active ? "rgba(255,255,255,0.14)" : "transparent", color: active ? "#fff" : "rgba(255,255,255,0.55)" }}
                >
                  <Icon size={14} fill={id === "home" || id === "tray" ? "currentColor" : "none"} fillOpacity={0.15} />
                </button>
              );
            })}
          </div>
          <span className="flex-1" />
          <span className="flex h-[26px] items-center gap-1 rounded-full bg-white/10 px-2.5 text-[12px] font-semibold text-white">
            87% <BatteryFull size={15} />
          </span>
          <span className="grid size-[26px] place-items-center rounded-full bg-white/10 text-white">
            <Settings size={13} strokeWidth={2.4} />
          </span>
          <button type="button" aria-label="Close" onClick={actions.close} className="grid size-[26px] place-items-center rounded-full bg-white/10 text-white">
            <X size={13} strokeWidth={2.6} />
          </button>
        </div>
        <div className="min-h-0 flex-1 px-1.5">
          <FadeIn k={tab}>
            <TabContent demo={demo} />
          </FadeIn>
        </div>
      </div>
    </FadeIn>
  );
}

function TabContent({ demo }: { demo: NotchDemo }) {
  switch (demo.tab) {
    case "home":
      return <HomeTab demo={demo} />;
    case "tray":
      return <TrayTab demo={demo} />;
    case "agents":
      return <AgentsTab />;
    case "clipboard":
      return <ClipboardTab />;
    case "teleprompter":
      return <TeleprompterTab />;
    case "voice":
      return <VoiceTab />;
    case "record":
      return <RecordTab />;
    case "game":
      return <GameTab />;
  }
}

function ApprovalCard({ demo }: { demo: NotchDemo }) {
  const { approval, actions } = demo;
  if (!approval) return null;
  return (
    <FadeIn k="card">
      <div className="flex h-full flex-col gap-2 px-3 pt-6 pb-3">
        <div className="flex items-center gap-1.5 text-[12px] whitespace-nowrap">
          <ClaudeTile size={18} />
          <Hand size={13} className="text-[var(--color-notch-orange)]" fill="currentColor" />
          <span className="font-semibold text-white">
            {APPROVAL.agent} wants to use {APPROVAL.tool}
          </span>
          <span className="flex-1" />
          <span className="flex items-center gap-1 text-white/55">
            <Folder size={12} /> {APPROVAL.project}
          </span>
        </div>
        <pre className="min-h-0 flex-1 overflow-auto rounded-[8px] bg-white/[0.08] p-2 font-mono text-[11px] leading-[1.5] whitespace-pre-wrap text-white/90 select-text">
          {approval.expanded ? APPROVAL.more : APPROVAL.command}
        </pre>
        <div className="flex items-center gap-2">
          <button type="button" onClick={actions.toggleApprovalDetail} className="text-[11px] text-white/55 hover:text-white/80">
            {approval.expanded ? "Show less" : "Show more"}
          </button>
          <span className="flex-1" />
          <button
            type="button"
            onClick={() => actions.resolveApproval(false)}
            className="flex h-[26px] items-center rounded-full bg-white/[0.14] px-3.5 text-[12px] font-semibold text-white hover:bg-white/20"
          >
            Deny
            <ShortcutHint k="D" />
          </button>
          <button
            type="button"
            onClick={() => actions.resolveApproval(true)}
            className="flex h-[26px] items-center rounded-full bg-[var(--color-notch-blue)] px-3.5 text-[12px] font-semibold text-white transition-opacity"
            style={{ opacity: approval.armed ? 1 : 0.5 }}
          >
            Allow once
            <ShortcutHint k="Y" />
          </button>
        </div>
      </div>
    </FadeIn>
  );
}
