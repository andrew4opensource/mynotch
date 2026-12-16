import { Accordion, AccordionContent, AccordionItem, AccordionTrigger } from "@/components/ui/accordion";
import { Reveal } from "./Reveal";

const FAQ = [
  {
    q: "Which Macs does it run on?",
    a: "Any Mac with macOS 26 or later. On a Mac with a notch it lives in the notch; on displays without one it appears as a small floating pill at the top of the screen.",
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
    a: "Some features need access that sandboxed App Store apps don't get, like installing Claude Code hooks in your home folder and reading what other apps are playing. Shipping outside the store keeps those features possible.",
  },
  {
    q: "How does the Claude Code integration work?",
    a: "Click Install in Settings → Agents. That adds hooks to ~/.claude/settings.json and saves a backup beside it. When Claude Code asks for permission, the card appears; answer it there or in Claude Code as usual. Other agents can connect through a local protocol.",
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
      </Reveal>
    </section>
  );
}
