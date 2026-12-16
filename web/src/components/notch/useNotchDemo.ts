"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { TABS, TRACK, type DemoFile, type Tab } from "./data";

export type DropTarget = "shelf" | "convert" | "airdrop";

export type ConvertJob = {
  files: DemoFile[];
  format: string | null;
  progress: number;
  results: DemoFile[];
};

const HOVER_OPEN_MS = 200;
const HOVER_CLOSE_MS = 250;
const ARM_MS = 700;

function convertedName(file: DemoFile, format: string) {
  const base = file.name.replace(/\.[^.]+$/, "");
  if (format === "Remove BG") return `${base} (no background).png`;
  if (format === "Copy Text") return `${base}.txt`;
  if (format === "Compress") return `${base} (compressed).${file.name.split(".").pop()}`;
  return `${base}.${format.toLowerCase()}`;
}

function kindFor(format: string, fallback: DemoFile["kind"]): DemoFile["kind"] {
  if (["MP3", "WAV", "M4A", "FLAC", "AIFF", "OGG"].includes(format)) return "audio";
  if (["MP4", "MOV", "WebM"].includes(format)) return "video";
  if (format === "PDF") return "pdf";
  if (["JPG", "PNG", "HEIC", "TIFF", "GIF", "Remove BG", "Compress"].includes(format)) return "image";
  return fallback;
}

export function useNotchDemo({ autoplayMusic = false } = {}) {
  const [open, setOpenState] = useState(false);
  const [tab, setTab] = useState<Tab>("home");
  const [pinned, setPinned] = useState(false);
  const [approval, setApproval] = useState<{ expanded: boolean; armed: boolean } | null>(null);
  const [agentWorking, setAgentWorking] = useState(false);
  const [playing, setPlaying] = useState(autoplayMusic);
  const [time, setTime] = useState(41);
  const [trayItems, setTrayItems] = useState<DemoFile[]>([]);
  const [convert, setConvert] = useState<ConvertJob | null>(null);
  const [airdropSent, setAirdropSent] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [touring, setTouring] = useState(false);

  const timers = useRef(new Set<ReturnType<typeof setTimeout>>());
  const hoverTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const tourTimer = useRef<ReturnType<typeof setInterval> | null>(null);

  const later = useCallback((fn: () => void, ms: number) => {
    const id = setTimeout(() => {
      timers.current.delete(id);
      fn();
    }, ms);
    timers.current.add(id);
    return id;
  }, []);

  useEffect(() => {
    const pending = timers.current;
    return () => {
      pending.forEach(clearTimeout);
      if (hoverTimer.current) clearTimeout(hoverTimer.current);
      if (tourTimer.current) clearInterval(tourTimer.current);
    };
  }, []);

  useEffect(() => {
    if (!playing) return;
    const id = setInterval(() => setTime((t) => (t + 0.25) % TRACK.duration), 250);
    return () => clearInterval(id);
  }, [playing]);

  const converting = !!convert?.format && convert.progress < 1;

  useEffect(() => {
    if (!converting) return;
    const id = setInterval(() => {
      setConvert((job) => {
        if (!job || !job.format) return job;
        const progress = Math.min(1, job.progress + 0.05);
        if (progress < 1) return { ...job, progress };
        const format = job.format;
        return {
          ...job,
          progress,
          results: job.files.map((f) => ({ id: `${f.id}-${format}`, name: convertedName(f, format), kind: kindFor(format, f.kind) })),
        };
      });
    }, 90);
    return () => clearInterval(id);
  }, [converting]);

  const stopTour = useCallback(() => {
    if (tourTimer.current) clearInterval(tourTimer.current);
    tourTimer.current = null;
    setTouring(false);
  }, []);

  const setOpen = useCallback((value: boolean) => {
    setOpenState(value);
    if (!value) setPinned(false);
  }, []);

  const hoverEnter = useCallback(() => {
    if (hoverTimer.current) clearTimeout(hoverTimer.current);
    hoverTimer.current = setTimeout(() => setOpenState(true), HOVER_OPEN_MS);
  }, []);

  const hoverLeave = useCallback(() => {
    if (hoverTimer.current) clearTimeout(hoverTimer.current);
    if (pinned || dragging) return;
    hoverTimer.current = setTimeout(() => {
      setOpenState(false);
      stopTour();
    }, HOVER_CLOSE_MS);
  }, [pinned, dragging, stopTour]);

  const unpin = useCallback(() => setPinned(false), []);

  const selectTab = useCallback(
    (next: Tab) => {
      stopTour();
      setTab(next);
    },
    [stopTour],
  );

  const openTab = useCallback(
    (next: Tab, pin = true) => {
      setTab(next);
      setOpenState(true);
      setPinned(pin);
    },
    [],
  );

  const close = useCallback(() => {
    stopTour();
    setOpenState(false);
    setPinned(false);
  }, [stopTour]);

  const triggerApproval = useCallback(() => {
    stopTour();
    setOpenState(false);
    setPinned(false);
    setAgentWorking(true);
    setApproval({ expanded: false, armed: false });
    later(() => setApproval((a) => (a ? { ...a, armed: true } : a)), ARM_MS);
  }, [later, stopTour]);

  const approvalRef = useRef(approval);
  useEffect(() => {
    approvalRef.current = approval;
  }, [approval]);

  const resolveApproval = useCallback(
    (allow: boolean) => {
      const a = approvalRef.current;
      if (!a || (allow && !a.armed)) return;
      approvalRef.current = null;
      setApproval(null);
      if (allow) {
        setAgentWorking(true);
        later(() => setAgentWorking(false), 4200);
      } else {
        setAgentWorking(false);
      }
    },
    [later],
  );

  const toggleApprovalDetail = useCallback(() => setApproval((a) => (a ? { ...a, expanded: !a.expanded } : a)), []);

  const playMusic = useCallback(() => {
    stopTour();
    setOpenState(false);
    setPinned(false);
    setPlaying(true);
  }, [stopTour]);

  const togglePlay = useCallback(() => setPlaying((p) => !p), []);
  const skip = useCallback((delta: number) => setTime((t) => (t + delta + TRACK.duration) % TRACK.duration), []);
  const seek = useCallback((fraction: number) => setTime(fraction * TRACK.duration), []);

  const startDrag = useCallback(() => {
    setDragging(true);
    stopTour();
  }, [stopTour]);

  const endDrag = useCallback(() => setDragging(false), []);

  const dragOverNotch = useCallback(() => {
    if (hoverTimer.current) clearTimeout(hoverTimer.current);
    setTab("tray");
    setOpenState(true);
  }, []);

  const dropFile = useCallback(
    (target: DropTarget, file: DemoFile) => {
      setDragging(false);
      setTab("tray");
      setOpenState(true);
      setPinned(true);
      if (target === "shelf") {
        setTrayItems((items) => (items.some((i) => i.id === file.id) ? items : [...items, file]));
      } else if (target === "convert") {
        setConvert({ files: [file], format: null, progress: 0, results: [] });
      } else {
        setAirdropSent(true);
        later(() => setAirdropSent(false), 2200);
      }
    },
    [later],
  );

  const openConverter = useCallback(() => {
    setConvert((job) => job ?? { files: trayItems.slice(0, 1), format: null, progress: 0, results: [] });
  }, [trayItems]);

  const startConvert = useCallback((format: string) => {
    setConvert((job) => (job && job.files.length ? { ...job, format, progress: 0, results: [] } : job));
  }, []);

  const keepResults = useCallback(() => {
    const results = convert?.results ?? [];
    setTrayItems((items) => [...items, ...results.filter((r) => !items.some((i) => i.id === r.id))]);
    setConvert(null);
  }, [convert]);

  const backToTray = useCallback(() => setConvert(null), []);
  const removeTrayItem = useCallback((id: string) => setTrayItems((items) => items.filter((i) => i.id !== id)), []);
  const clearTray = useCallback(() => setTrayItems([]), []);

  const startTour = useCallback(() => {
    stopTour();
    setApproval(null);
    let i = 0;
    setTab(TABS[0].id);
    setOpenState(true);
    setPinned(true);
    setTouring(true);
    tourTimer.current = setInterval(() => {
      i += 1;
      if (i >= TABS.length) {
        stopTour();
        setTab("home");
        return;
      }
      setTab(TABS[i].id);
    }, 1700);
  }, [stopTour]);

  useEffect(() => {
    if (!approval) return;
    const onKey = (e: KeyboardEvent) => {
      if (!e.ctrlKey || !e.altKey) return;
      if (e.code === "KeyY") {
        e.preventDefault();
        resolveApproval(true);
      } else if (e.code === "KeyD") {
        e.preventDefault();
        resolveApproval(false);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [approval, resolveApproval]);

  const display: "card" | "open" | "closed" = approval ? "card" : open ? "open" : "closed";

  const activity: "conversion" | "agent" | "music" | "none" = converting
    ? "conversion"
    : agentWorking
      ? "agent"
      : playing
        ? "music"
        : "none";

  return useMemo(
    () => ({
      display,
      activity,
      open,
      tab,
      pinned,
      approval,
      agentWorking,
      playing,
      time,
      trayItems,
      convert,
      airdropSent,
      dragging,
      touring,
      actions: {
        setOpen,
        hoverEnter,
        hoverLeave,
        unpin,
        selectTab,
        openTab,
        close,
        triggerApproval,
        resolveApproval,
        toggleApprovalDetail,
        playMusic,
        togglePlay,
        skip,
        seek,
        startDrag,
        endDrag,
        dragOverNotch,
        dropFile,
        openConverter,
        startConvert,
        keepResults,
        backToTray,
        removeTrayItem,
        clearTray,
        startTour,
        stopTour,
      },
    }),
    [
      display, activity, open, tab, pinned, approval, agentWorking, playing, time, trayItems, convert, airdropSent, dragging, touring,
      setOpen, hoverEnter, hoverLeave, unpin, selectTab, openTab, close, triggerApproval, resolveApproval, toggleApprovalDetail,
      playMusic, togglePlay, skip, seek, startDrag, endDrag, dragOverNotch, dropFile, openConverter, startConvert, keepResults,
      backToTray, removeTrayItem, clearTray, startTour, stopTour,
    ],
  );
}

export type NotchDemo = ReturnType<typeof useNotchDemo>;
