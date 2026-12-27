import type { ReactNode } from "react";
import {
  Bookmark,
  CalendarClock,
  ClipboardList,
  Gamepad2,
  Hand,
  Mic,
  CircleDot,
  StickyNote,
  TextAlignCenter,
  Timer,
  Webcam,
} from "lucide-react";
import SpotlightCard from "@/components/reactbits/SpotlightCard";
import { AppleMusicTile, ClaudeTile, SpotifyTile } from "@/components/notch/brand";
import { Artwork } from "@/components/notch/parts";
import { Reveal } from "./Reveal";

function Tile({ className, children }: { className?: string; children: ReactNode }) {
  return (
    <SpotlightCard
      theme="dark"
      spotlightColor="rgba(255, 255, 255, 0.10)"
      className={`bento-tile !rounded-[28px] border border-white/[0.07] !bg-[#0f0f11] !p-7 sm:!p-8 ${className ?? ""}`}
    >
      {children}
    </SpotlightCard>
  );
}

function Eyebrow({ children, color }: { children: ReactNode; color: string }) {
  return (
    <p className="text-[14px] font-semibold" style={{ color }}>
      {children}
    </p>
  );
}

const SMALL = [
  { Icon: CalendarClock, color: "#ff453a", title: "Calendar", text: "Today's events at a glance, and a countdown in the notch five minutes before a meeting." },
  { Icon: Timer, color: "#ff9f0a", title: "Pomodoro timer", text: "25 minutes of focus, 5 of rest. It keeps time through sleep and shows the last minute in the notch." },
  { Icon: ClipboardList, color: "#0a84ff", title: "Clipboard history", text: "Text, links and images you copied, for 7 days. Password manager copies are skipped." },
  { Icon: TextAlignCenter, color: "#bf5af2", title: "Teleprompter", text: "Your script scrolls right under the camera, and stays hidden from screen sharing by default." },
  { Icon: CircleDot, color: "#ff453a", title: "Screen recording", text: "Record the screen, one window or an area, with your camera in a bubble." },
  { Icon: Webcam, color: "#64d2ff", title: "Mirror", text: "A quick look at your camera before a call. It keeps your face centered while you look at the screen, and stops the moment the notch closes." },
  { Icon: Bookmark, color: "#30d158", title: "Bookmarks", text: "Apps, folders and links, one click away." },
  { Icon: StickyNote, color: "#ffd60a", title: "Notes", text: "One scratchpad, saved on your Mac as you type." },
  { Icon: Gamepad2, color: "#ff6a3d", title: "Games", text: "Nine small games for the wait while a build runs." },
];

export function Features() {
  return (
    <section id="features" className="scroll-mt-12 bg-black px-5 py-28 sm:py-36">
      <Reveal className="mx-auto max-w-[980px] text-center">
        <h2 className="text-[40px] leading-[1.08] font-semibold tracking-display text-balance sm:text-[56px]">
          A lot fits in a notch.
        </h2>
        <p className="mx-auto mt-4 max-w-[620px] text-[19px] leading-snug text-white/60">
          More than a dozen tools, one hover away. Each one stays out of the way until you need it, and you choose which tabs and games show up.
        </p>
      </Reveal>

      <Reveal stagger=".bento-tile" className="mx-auto mt-16 grid max-w-[1080px] grid-cols-1 gap-4 md:grid-cols-6">
        <Tile className="md:col-span-4 md:row-span-2">
          <Eyebrow color="#ff9f0a">Coding agents</Eyebrow>
          <h3 className="mt-2 max-w-[460px] text-[28px] leading-tight font-semibold tracking-display sm:text-[36px]">
            Approve the agent without leaving your window.
          </h3>
          <p className="mt-3 max-w-[480px] text-[17px] leading-snug text-white/60">
            When Claude Code, Codex or OpenCode asks for permission, a card drops from the notch on the display you are using. Allow once or deny, by click or
            shortcut. mynotch never approves anything on its own.
          </p>
          <div className="mt-8 rounded-[22px] bg-black p-4 ring-1 ring-white/[0.08] sm:p-5">
            <div className="flex items-center gap-2 text-[13px]">
              <ClaudeTile size={20} />
              <Hand size={14} className="text-[#ff9f0a]" fill="currentColor" />
              <span className="font-semibold">Claude Code wants to use Bash</span>
            </div>
            <pre className="mt-3 overflow-x-auto rounded-[10px] bg-white/[0.08] p-3 font-mono text-[12px] text-white/85">rm -rf node_modules &amp;&amp; pnpm install</pre>
            <div className="mt-3 flex justify-end gap-2 text-[13px] font-semibold">
              <span className="rounded-full bg-white/[0.14] px-4 py-1.5">
                Deny <span className="opacity-60">⌃⌥D</span>
              </span>
              <span className="rounded-full bg-[#0a84ff] px-4 py-1.5">
                Allow once <span className="opacity-60">⌃⌥Y</span>
              </span>
            </div>
          </div>
          <p className="mt-5 text-[14px] text-white/45">Plus live sessions, including Antigravity and Gemini CLI, a jump to any of them, and your Claude Code, Codex or Antigravity plan usage.</p>
        </Tile>

        <Tile className="flex flex-col md:col-span-2 md:row-span-2">
          <Eyebrow color="#ff6a6a">Music</Eyebrow>
          <h3 className="mt-2 text-[26px] leading-tight font-semibold tracking-display">Lyrics, right where you look.</h3>
          <p className="mt-3 text-[16px] leading-snug text-white/60">
            What&apos;s playing in any app, browsers included (you see the site&apos;s logo, not the browser&apos;s), with synced lyrics and a wave that moves with the sound.
          </p>
          <div className="mt-auto pt-8">
            <div className="mx-auto w-full max-w-[280px] rounded-b-[22px] bg-black px-4 pt-3 pb-4 ring-1 ring-white/[0.08]">
              <div className="flex items-center justify-between">
                <Artwork size={22} radius={5} />
                <span className="flex h-4 items-end gap-[2px]">
                  {[7, 13, 16, 10, 5].map((h, i) => (
                    <span key={i} className="w-[2.5px] rounded-full bg-white" style={{ height: h }} />
                  ))}
                </span>
              </div>
              <div className="mt-2 space-y-1 text-center text-[12px] font-semibold">
                <p className="scale-90 text-white/35 blur-[0.5px]">every one a word we never said</p>
                <p>and if the city falls asleep without us</p>
                <p className="scale-90 text-white/35 blur-[0.5px]">let it dream of somewhere slow</p>
              </div>
            </div>
            <div className="mt-4 flex items-center justify-center gap-2">
              <SpotifyTile size={22} />
              <AppleMusicTile size={22} />
              <span className="text-[13px] text-white/45">and any browser tab</span>
            </div>
          </div>
        </Tile>

        <Tile className="md:col-span-3">
          <Eyebrow color="#0a84ff">Tray and Convert</Eyebrow>
          <h3 className="mt-2 text-[24px] leading-tight font-semibold tracking-display">Drop it on the notch. Take it anywhere.</h3>
          <p className="mt-3 text-[16px] leading-snug text-white/60">
            Keep files, folders and links in the Tray, send them by AirDrop, or convert pictures, sound, video and PDFs on your Mac.
          </p>
          <div className="mt-6 flex flex-wrap gap-1.5">
            {["HEIC → JPG", "MOV → GIF", "WAV → MP3", "PDF → PNG", "Remove BG", "Copy Text"].map((c) => (
              <span key={c} className="rounded-full bg-white/10 px-3 py-1.5 text-[12px] font-semibold">
                {c}
              </span>
            ))}
          </div>
        </Tile>

        <Tile className="md:col-span-3">
          <Eyebrow color="#30d158">Voice notes</Eyebrow>
          <h3 className="mt-2 text-[24px] leading-tight font-semibold tracking-display">Speak. Whisper writes it down.</h3>
          <p className="mt-3 text-[16px] leading-snug text-white/60">
            Press ⌃⌥R anywhere. Whisper runs on your Mac and handles Indonesian and English in the same sentence.
          </p>
          <div className="mt-6 flex items-center gap-3 rounded-[16px] bg-white/[0.06] p-3">
            <span className="grid size-9 shrink-0 place-items-center rounded-full bg-[rgba(255,69,58,0.8)]">
              <Mic size={16} />
            </span>
            <p className="text-[13px] leading-snug text-white/80">&ldquo;Oke jadi hero-nya pakai MacBook, then the Try section should feel real.&rdquo;</p>
          </div>
        </Tile>

        {SMALL.map(({ Icon, color, title, text }) => (
          <Tile key={title} className="md:col-span-2">
            <span className="grid size-10 place-items-center rounded-[12px]" style={{ background: `${color}22`, color }}>
              <Icon size={20} strokeWidth={1.8} />
            </span>
            <h3 className="mt-5 text-[19px] font-semibold tracking-tight">{title}</h3>
            <p className="mt-1.5 text-[15px] leading-snug text-white/55">{text}</p>
          </Tile>
        ))}
      </Reveal>
    </section>
  );
}
