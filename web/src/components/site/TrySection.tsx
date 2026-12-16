"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { Hand, LayoutGrid, MousePointer2, Music2, Inbox } from "lucide-react";
import { DESKTOP_FILES, TABS } from "@/components/notch/data";
import { Notch } from "@/components/notch/Notch";
import { FileThumb } from "@/components/notch/parts";
import { Desktop, ScaledStage } from "@/components/notch/Stage";
import { DRAG_TYPE } from "@/components/notch/TrayTab";
import { useNotchDemo, type NotchDemo } from "@/components/notch/useNotchDemo";
import { Reveal } from "./Reveal";

const STAGE_H = 540;

function useIsTouch() {
  const [touch, setTouch] = useState(false);
  useEffect(() => {
    const mq = window.matchMedia("(hover: none)");
    const update = () => setTouch(mq.matches);
    update();
    mq.addEventListener("change", update);
    return () => mq.removeEventListener("change", update);
  }, []);
  return touch;
}

function useAutoplay(demo: NotchDemo, enabled: boolean) {
  const actionsRef = useRef(demo.actions);
  useEffect(() => {
    actionsRef.current = demo.actions;
  }, [demo.actions]);
  useEffect(() => {
    if (!enabled) return;
    const actions = new Proxy({} as NotchDemo["actions"], {
      get: (_, key: keyof NotchDemo["actions"]) => actionsRef.current[key],
    });
    const steps: [() => void, number][] = [
      [() => actions.playMusic(), 5200],
      [() => actions.openTab("home"), 3800],
      [() => actions.dropFile("shelf", DESKTOP_FILES[0]), 2600],
      [() => actions.dropFile("convert", DESKTOP_FILES[0]), 1800],
      [() => actions.startConvert("JPG"), 3600],
      [() => actions.openTab("agents"), 2800],
      [() => { actions.backToTray(); actions.clearTray(); actions.close(); }, 900],
      [() => actions.triggerApproval(), 3600],
      [() => actions.resolveApproval(true), 4600],
    ];
    let i = 0;
    let id: ReturnType<typeof setTimeout>;
    const run = () => {
      const [fn, wait] = steps[i % steps.length];
      fn();
      i += 1;
      id = setTimeout(run, wait);
    };
    id = setTimeout(run, 600);
    return () => clearTimeout(id);
  }, [enabled]);
}

export function TrySection() {
  const demo = useNotchDemo();
  const touch = useIsTouch();
  useAutoplay(demo, touch);
  const { actions } = demo;

  const chips: { label: string; icon: ReactNode; onClick: () => void; active: boolean }[] = [
    { label: "Claude Code approval", icon: <Hand size={15} />, onClick: actions.triggerApproval, active: demo.display === "card" },
    { label: "Music and lyrics", icon: <Music2 size={15} />, onClick: actions.playMusic, active: demo.display === "closed" && demo.activity === "music" },
    { label: "Tray", icon: <Inbox size={15} />, onClick: () => actions.openTab("tray"), active: demo.display === "open" && demo.tab === "tray" },
    { label: "Tour the tabs", icon: <LayoutGrid size={15} />, onClick: actions.startTour, active: demo.touring },
  ];

  return (
    <section id="try" className="relative scroll-mt-12 bg-black px-5 py-28 sm:py-36">
      <Reveal className="mx-auto max-w-[980px] text-center">
        <h2 className="text-[40px] leading-[1.08] font-semibold tracking-display sm:text-[56px]">Try mynotch.</h2>
        <p className="mx-auto mt-4 max-w-[620px] text-[19px] leading-snug text-white/60">
          {touch
            ? "Watch it run: music, the tray, the converter and a Claude Code approval."
            : "Hover the notch to open it. Drag a file from the desktop onto it. Or start with one of these."}
        </p>
      </Reveal>

      <div className="mx-auto mt-12 max-w-[1180px]">
        {!touch && (
          <div className="mb-6 flex flex-wrap items-center justify-center gap-2.5" role="group" aria-label="Demo scenarios">
            {chips.map((c) => (
              <button
                type="button"
                key={c.label}
                onClick={c.onClick}
                aria-pressed={c.active}
                className="flex h-10 items-center gap-2 rounded-full border px-4 text-[14px] font-medium transition-colors"
                style={{
                  borderColor: c.active ? "rgba(255,255,255,0.5)" : "rgba(255,255,255,0.14)",
                  background: c.active ? "rgba(255,255,255,0.12)" : "rgba(255,255,255,0.04)",
                  color: c.active ? "#fff" : "rgba(255,255,255,0.75)",
                }}
              >
                {c.icon}
                {c.label}
              </button>
            ))}
          </div>
        )}
        <div className="overflow-hidden rounded-[22px] shadow-[0_0_0_1px_rgba(255,255,255,0.08),0_40px_120px_-40px_rgba(107,47,214,0.45)]">
          <ScaledStage height={STAGE_H}>
            <Desktop height={STAGE_H} radius={0} notch={<Notch demo={demo} interactive={!touch} />}>
              <DesktopFiles demo={demo} touch={touch} />
              {!touch && demo.display === "closed" && demo.activity === "none" && <HoverHint />}
            </Desktop>
          </ScaledStage>
        </div>
        {!touch && (
          <p className="mt-4 text-center text-[13px] text-white/40">
            When a request is showing, ⌃⌥Y allows it and ⌃⌥D denies it. {TABS.length} tabs, all clickable.
          </p>
        )}
      </div>
    </section>
  );
}

function DesktopFiles({ demo, touch }: { demo: NotchDemo; touch: boolean }) {
  return (
    <div className="absolute top-[236px] right-6 z-0 grid grid-cols-2 gap-x-2 gap-y-5">
      {DESKTOP_FILES.map((f) => {
        const inTray = demo.trayItems.some((i) => i.id === f.id);
        return (
          <div
            key={f.id}
            draggable={!touch}
            onDragStart={(e) => {
              e.dataTransfer.setData(DRAG_TYPE, f.id);
              e.dataTransfer.setData("text/plain", f.id);
              e.dataTransfer.effectAllowed = "copy";
              demo.actions.startDrag();
            }}
            onDragEnd={demo.actions.endDrag}
            className="flex w-[96px] cursor-grab flex-col items-center gap-1.5 active:cursor-grabbing"
            style={{ opacity: inTray ? 0.45 : 1 }}
          >
            <FileThumb file={f} size={52} />
            <span className="line-clamp-2 rounded-[4px] px-1 text-center text-[11px] leading-tight font-medium text-white [text-shadow:0_1px_2px_rgba(0,0,0,0.6)]">
              {f.name}
            </span>
          </div>
        );
      })}
    </div>
  );
}

function HoverHint() {
  return (
    <div className="pointer-events-none absolute top-12 left-1/2 flex -translate-x-1/2 animate-in items-center gap-1.5 rounded-full bg-white/10 px-3 py-1.5 text-[12px] text-white/80 backdrop-blur fade-in-0 duration-500">
      <MousePointer2 size={12} className="-rotate-12" /> Hover the notch
    </div>
  );
}
