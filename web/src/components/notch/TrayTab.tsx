"use client";

import { useState, type DragEvent, type ReactNode } from "react";
import { ChevronLeft, Settings as Gear, Radio, RefreshCw, Trash2, Inbox, X, CircleCheck } from "lucide-react";
import { DESKTOP_FILES, FORMATS, type DemoFile } from "./data";
import { FileThumb } from "./parts";
import type { DropTarget, NotchDemo } from "./useNotchDemo";

export const DRAG_TYPE = "application/x-mynotch-file";

export function fileFromDrag(e: DragEvent): DemoFile | undefined {
  const id = e.dataTransfer.getData(DRAG_TYPE) || e.dataTransfer.getData("text/plain");
  return DESKTOP_FILES.find((f) => f.id === id);
}

function useDropZone(demo: NotchDemo, target: DropTarget) {
  const [over, setOver] = useState(false);
  return {
    over,
    props: {
      onDragOver: (e: DragEvent) => {
        e.preventDefault();
        e.dataTransfer.dropEffect = "copy";
        if (!over) setOver(true);
      },
      onDragLeave: () => setOver(false),
      onDrop: (e: DragEvent) => {
        e.preventDefault();
        e.stopPropagation();
        setOver(false);
        const file = fileFromDrag(e);
        if (file) demo.actions.dropFile(target, file);
      },
    },
  };
}

function Column({
  icon,
  label,
  sub,
  over,
  onClick,
  dropProps,
}: {
  icon: ReactNode;
  label: string;
  sub: string;
  over: boolean;
  onClick?: () => void;
  dropProps: ReturnType<typeof useDropZone>["props"];
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      {...dropProps}
      className="flex h-full w-[140px] shrink-0 flex-col items-center justify-center gap-1.5 rounded-[14px] transition-colors"
      style={{ background: over ? "rgba(255,255,255,0.14)" : "transparent", color: over ? "#fff" : "rgba(255,255,255,0.7)" }}
    >
      {icon}
      <span className="text-[12px] font-medium">{label}</span>
      <span className="text-[10px] text-white/50">{sub}</span>
    </button>
  );
}

export function TrayTab({ demo }: { demo: NotchDemo }) {
  if (demo.convert) return <Converter demo={demo} />;
  return <Shelf demo={demo} />;
}

function Shelf({ demo }: { demo: NotchDemo }) {
  const airdrop = useDropZone(demo, "airdrop");
  const convert = useDropZone(demo, "convert");
  const shelf = useDropZone(demo, "shelf");
  const { trayItems, actions, airdropSent } = demo;
  return (
    <div className="flex h-full py-3.5">
      <Column
        icon={airdropSent ? <CircleCheck size={30} strokeWidth={1.6} className="text-[var(--color-notch-blue)]" /> : <Radio size={30} strokeWidth={1.6} />}
        label="AirDrop"
        sub={airdropSent ? "Sent" : trayItems.length ? "Click to send all" : "Drop to send"}
        over={airdrop.over}
        dropProps={airdrop.props}
      />
      <div className="mx-1 w-px bg-white/10" />
      <Column
        icon={<RefreshCw size={28} strokeWidth={1.6} />}
        label="Convert"
        sub={trayItems.length ? "Click to open" : "Drop or paste a link"}
        over={convert.over}
        onClick={trayItems.length ? actions.openConverter : undefined}
        dropProps={convert.props}
      />
      <div className="mx-1 w-px bg-white/10" />
      <div
        {...shelf.props}
        className="ml-2.5 flex min-w-0 flex-1 items-center rounded-[14px] transition-colors"
        style={{ background: shelf.over ? "rgba(255,255,255,0.08)" : "transparent" }}
      >
        {trayItems.length === 0 ? (
          <div className="flex w-full flex-col items-center justify-center gap-2 text-white/55">
            <Inbox size={30} strokeWidth={1.5} />
            <span className="text-[12px]">Drop Files, Folders and Links Here</span>
          </div>
        ) : (
          <div className="flex w-full items-center gap-1.5 overflow-x-auto px-2">
            {trayItems.map((f) => (
              <div key={f.id} className="group relative flex w-[92px] shrink-0 flex-col items-center gap-1 rounded-[10px] p-1 hover:bg-white/10">
                <FileThumb file={f} />
                <span className="line-clamp-2 h-7 text-center text-[11px] leading-[14px] break-all text-white/85">{f.name}</span>
                <button
                  type="button"
                  aria-label={`Remove ${f.name}`}
                  onClick={() => actions.removeTrayItem(f.id)}
                  className="absolute top-0.5 right-1 hidden size-[14px] place-items-center rounded-full bg-white/70 text-black group-hover:grid"
                >
                  <X size={9} strokeWidth={3} />
                </button>
              </div>
            ))}
            <button type="button" aria-label="Clear tray" onClick={actions.clearTray} className="ml-auto grid size-[26px] shrink-0 place-items-center rounded-full bg-white/10 text-white/70">
              <Trash2 size={12} />
            </button>
          </div>
        )}
      </div>
    </div>
  );
}

function Converter({ demo }: { demo: NotchDemo }) {
  const job = demo.convert!;
  const { actions } = demo;
  const kind = job.files[0]?.kind ?? "image";
  const running = !!job.format && job.progress < 1;
  const done = !!job.format && job.progress >= 1;
  const gearColor = running ? "var(--color-notch-orange)" : "rgba(255,255,255,0.55)";
  return (
    <div className="flex h-full gap-3 py-3">
      <div className="flex w-[150px] shrink-0 flex-col gap-2">
        <button type="button" onClick={actions.backToTray} className="flex w-fit items-center gap-0.5 rounded-full bg-white/10 px-2 py-1 text-[10px] font-semibold text-white">
          <ChevronLeft size={11} strokeWidth={3} /> Tray
        </button>
        <div className="flex flex-1 items-center gap-2">
          {job.files.map((f) => (
            <div key={f.id} className="flex min-w-0 items-center gap-2">
              <FileThumb file={f} size={44} />
              <span className="line-clamp-3 text-[11px] break-all text-white/80">{f.name}</span>
            </div>
          ))}
        </div>
      </div>
      <div className="flex w-[170px] shrink-0 flex-col items-center justify-center gap-2">
        <div className="flex items-center gap-1.5">
          <span className="h-[30px] w-[5px] rounded-full bg-white/35" />
          <div className="relative h-[66px] w-[110px] rounded-[14px] bg-white/[0.07]">
            <Gear
              size={34}
              className="absolute top-[9px] left-[24px]"
              style={{ color: gearColor, animation: running ? "notch-spin 1.6s linear infinite" : undefined }}
            />
            <Gear
              size={24}
              className="absolute top-[30px] left-[56px]"
              style={{ color: gearColor, animation: running ? "notch-spin 1.1s linear infinite reverse" : undefined }}
            />
          </div>
          <span className="h-[30px] w-[5px] rounded-full bg-white/35" />
        </div>
        <span className="h-1 w-[110px] overflow-hidden rounded-full bg-white/10" style={{ opacity: running ? 1 : 0 }}>
          <span className="block h-full bg-[var(--color-notch-orange)]" style={{ width: `${job.progress * 100}%` }} />
        </span>
      </div>
      <div className="flex min-w-0 flex-1 flex-col justify-center gap-2.5">
        {done ? (
          <>
            <div className="flex items-center gap-2">
              <span className="text-[12px] font-semibold text-white">Done</span>
              <button type="button" onClick={actions.keepResults} className="rounded-full bg-white/10 px-2 py-1 text-[10px] font-semibold text-white">
                Keep in Tray
              </button>
            </div>
            <div className="flex gap-2">
              {job.results.map((r) => (
                <div key={r.id} className="flex w-[120px] items-center gap-2">
                  <FileThumb file={r} size={44} />
                  <span className="line-clamp-3 text-[11px] break-all text-white/85">{r.name}</span>
                </div>
              ))}
            </div>
          </>
        ) : (
          <>
            <div className="flex items-center gap-2">
              <span className="text-[12px] font-semibold text-white">
                Convert {job.files.length === 1 ? "1 file" : `${job.files.length} files`} to
              </span>
              <button type="button" aria-label="Cancel" onClick={actions.backToTray} className="grid size-[18px] place-items-center rounded-full bg-white/10 text-white/70">
                <X size={10} strokeWidth={3} />
              </button>
            </div>
            <div className="flex flex-wrap gap-1.5">
              {FORMATS[kind].map((format) => (
                <button
                  type="button"
                  key={format}
                  disabled={running}
                  onClick={() => actions.startConvert(format)}
                  className="rounded-full px-3.5 py-2 text-[12px] font-semibold text-white transition-colors active:bg-white/25 disabled:opacity-35"
                  style={{ background: job.format === format ? "rgba(255,159,10,0.35)" : "rgba(255,255,255,0.1)" }}
                >
                  {format}
                </button>
              ))}
            </div>
          </>
        )}
      </div>
    </div>
  );
}
