"use client";

import { useState } from "react";
import { Accordion, AccordionContent, AccordionItem, AccordionTrigger } from "@/components/ui/accordion";
import { Reveal } from "./Reveal";

const FAQ = [
  {
    q: "Which Macs does it run on?",
    a: "Any Mac with macOS 15 or later. On a Mac with a notch it lives in the notch; on displays without one it appears as a small floating pill at the top of the screen.",
  },
  {
    q: "When can I download it?",
    a: "Now. Download the notarized DMG from the latest GitHub release, open it, and drag mynotch to Applications. It is signed and checked by Apple, so macOS opens it without a warning.",
  },
  {
    q: "How much does it cost?",
    a: "Nothing. mynotch is free and open source under the MIT license.",
  },
  {
    q: "Why isn't it on the Mac App Store?",
    a: "Some features need access that sandboxed App Store apps don't get, like installing coding agent hooks in your home folder and reading what other apps are playing. Shipping outside the store keeps those features possible.",
  },
  {
    q: "Which coding agents work with it?",
    a: "Claude Code, Codex, Antigravity, Gemini CLI and OpenCode. Click Install next to each one in Settings → Agents. That adds hooks to the agent's settings file and saves a backup beside it; OpenCode gets a small plugin instead. Claude Code, Codex and OpenCode can be approved from the notch. Antigravity and Gemini CLI show their status only, because their hooks can't answer a permission request. Other agents can connect through a local protocol.",
  },
  {
    q: "Do I need anything else installed?",
    a: "No. A few extras use free tools you install yourself: ffmpeg for MP3, OGG and WebM conversion, and yt-dlp for downloading a video from a link (brew install ffmpeg yt-dlp). Without them, those options are greyed out.",
  },
  {
    q: "Which music apps does the player support?",
    a: "Anything that reports what is playing, including Spotify, Apple Music and browsers. If that stops working on a future macOS, you can allow Apple Music or Spotify directly in Settings → Player.",
  },
];

type Status = "idle" | "sending" | "sent" | "error";

function AskForm() {
  const [status, setStatus] = useState<Status>("idle");

  async function onSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const data = new FormData(form);
    setStatus("sending");
    try {
      const res = await fetch("/api/question", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          question: data.get("question"),
          contact: data.get("contact"),
          website: data.get("website"),
        }),
      });
      if (!res.ok) throw new Error();
      form.reset();
      setStatus("sent");
    } catch {
      setStatus("error");
    }
  }

  const field =
    "w-full rounded-xl border border-white/10 bg-white/[0.04] px-4 py-3 text-[16px] text-white placeholder:text-white/35 outline-none transition-colors focus:border-white/30";

  return (
    <div className="mt-16">
      <h3 className="text-[22px] font-semibold tracking-display">Still curious?</h3>
      <p className="mt-2 text-[16px] text-white/60">Ask anything. Add an email or handle if you want a reply.</p>
      <form onSubmit={onSubmit} className="mt-6 space-y-3">
        <textarea name="question" required minLength={3} maxLength={1000} rows={4} placeholder="Your question" className={field} />
        <input name="contact" maxLength={200} placeholder="Email or handle (optional)" className={field} />
        <input name="website" tabIndex={-1} autoComplete="off" aria-hidden="true" className="hidden" />
        <div className="flex items-center gap-4">
          <button
            type="submit"
            disabled={status === "sending"}
            className="rounded-full bg-white px-5 py-2.5 text-[15px] font-semibold text-black transition-opacity hover:opacity-85 disabled:opacity-50"
          >
            {status === "sending" ? "Sending…" : "Send question"}
          </button>
          {status === "sent" && <span className="text-[15px] text-white/60">Thanks, got it.</span>}
          {status === "error" && <span className="text-[15px] text-red-400">Something went wrong. Try again.</span>}
        </div>
      </form>
    </div>
  );
}

export function Faq() {
  return (
    <section id="faq" className="scroll-mt-12 border-t border-white/[0.06] bg-black px-5 py-28 sm:py-36">
      <Reveal className="mx-auto max-w-[760px]">
        <h2 className="text-center text-[40px] leading-[1.08] font-semibold tracking-display sm:text-[56px]">Questions.</h2>
        <Accordion type="single" collapsible className="mt-12">
          {FAQ.map((item) => (
            <AccordionItem key={item.q} value={item.q} className="border-white/10">
              <AccordionTrigger className="py-5 text-[17px] font-semibold hover:no-underline">{item.q}</AccordionTrigger>
              <AccordionContent className="pb-5 text-[16px] leading-relaxed text-white/60">{item.a}</AccordionContent>
            </AccordionItem>
          ))}
        </Accordion>
        <AskForm />
      </Reveal>
    </section>
  );
}
