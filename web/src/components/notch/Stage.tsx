"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { Search, Wifi } from "lucide-react";

export const STAGE_W = 1080;

export function useScale(naturalWidth: number) {
  const ref = useRef<HTMLDivElement>(null);
  const [scale, setScale] = useState(1);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const ro = new ResizeObserver(([entry]) => setScale(Math.min(1.25, entry.contentRect.width / naturalWidth)));
    ro.observe(el);
    return () => ro.disconnect();
  }, [naturalWidth]);
  return { ref, scale };
}

export function ScaledStage({ height, children, className }: { height: number; children: ReactNode; className?: string }) {
  const { ref, scale } = useScale(STAGE_W);
  return (
    <div ref={ref} className={`relative w-full ${className ?? ""}`} style={{ height: height * scale }}>
      <div className="absolute top-0 left-1/2 origin-top" style={{ width: STAGE_W, height, transform: `translateX(-50%) scale(${scale})` }}>
        {children}
      </div>
    </div>
  );
}

export const WALLPAPER =
  "radial-gradient(80% 70% at 15% 100%, #ff6a3d55 0%, transparent 60%), radial-gradient(70% 80% at 90% 90%, #6b2fd666 0%, transparent 60%), radial-gradient(90% 70% at 50% 0%, #1b2a6b 0%, transparent 70%), linear-gradient(180deg, #0b1030 0%, #120b24 55%, #1a0d1c 100%)";

export function Desktop({ height, notch, children, radius = 18 }: { height: number; notch: ReactNode; children?: ReactNode; radius?: number }) {
  return (
    <div className="relative h-full w-full overflow-hidden" style={{ height, borderRadius: `${radius}px ${radius}px 0 0`, background: WALLPAPER }}>
      <MenuBar />
      <div className="absolute top-0 left-1/2 z-20 -translate-x-1/2">{notch}</div>
      {children}
    </div>
  );
}

function MenuBar() {
  return (
    <div className="absolute inset-x-0 top-0 z-10 flex h-8 items-center justify-between bg-black/20 px-5 text-[13px] text-white/90 backdrop-blur-md">
      <div className="flex items-center gap-5">
        <span className="font-bold">Finder</span>
        <span>File</span>
        <span>Edit</span>
        <span>View</span>
        <span>Go</span>
        <span>Window</span>
      </div>
      <div className="flex items-center gap-4">
        <Wifi size={14} />
        <Search size={13} />
        <span>Wed 16 Dec 09:41</span>
      </div>
    </div>
  );
}
