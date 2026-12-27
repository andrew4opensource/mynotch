import { AudioLines, CalendarCheck, ClipboardList, Cpu, Hand, KeyRound } from "lucide-react";
import { Reveal } from "./Reveal";

const POINTS = [
  { Icon: Cpu, title: "Transcription on device", text: "Whisper runs on your Mac. Voice notes and their audio never leave it." },
  { Icon: ClipboardList, title: "Clipboard stays local", text: "History is kept on this Mac for 7 days or 200 items. Concealed copies from password managers are skipped." },
  { Icon: CalendarCheck, title: "Calendar is read only", text: "Events are read on this Mac to show your day. Nothing is changed or sent anywhere." },
  { Icon: AudioLines, title: "Sound is measured, not saved", text: "The music wave only measures system audio levels. Turn it off any time in Settings." },
  { Icon: Hand, title: "No auto-approve", text: "mynotch never approves a request on its own. It never writes permission rules either." },
  { Icon: KeyRound, title: "Your sign-in stays yours", text: "Plan usage comes from each agent's own command. mynotch never reads your token." },
];

export function Privacy() {
  return (
    <section id="privacy" className="scroll-mt-12 border-t border-white/[0.06] bg-[#050506] px-5 py-28 sm:py-36">
      <Reveal className="mx-auto max-w-[980px] text-center">
        <p className="text-[17px] font-semibold text-[#30d158]">Privacy</p>
        <h2 className="mt-2 text-[40px] leading-[1.08] font-semibold tracking-display text-balance sm:text-[56px]">
          What happens on your Mac stays on your Mac.
        </h2>
      </Reveal>
      <Reveal stagger=".privacy-item" className="mx-auto mt-16 grid max-w-[1080px] gap-x-10 gap-y-12 sm:grid-cols-2 lg:grid-cols-3">
        {POINTS.map(({ Icon, title, text }) => (
          <div key={title} className="privacy-item">
            <Icon size={28} strokeWidth={1.5} className="text-white/80" />
            <h3 className="mt-4 text-[19px] font-semibold tracking-tight">{title}</h3>
            <p className="mt-2 text-[16px] leading-snug text-white/55">{text}</p>
          </div>
        ))}
      </Reveal>
      <p className="mx-auto mt-16 max-w-[720px] text-center text-[14px] leading-relaxed text-white/45">
        One thing does leave your Mac: to find synced lyrics, the track&apos;s title, artist, album and length are sent to LRCLIB. You can turn this off in
        Settings → Player.
      </p>
    </section>
  );
}
