import { GithubMark } from "@/components/notch/brand";
import { site } from "@/lib/site";
import { AvailabilityBadge, StarButton } from "./Cta";
import { Reveal } from "./Reveal";

export function OpenSource() {
  return (
    <section className="relative overflow-hidden bg-black px-5 py-28 sm:py-40">
      <div
        aria-hidden
        className="pointer-events-none absolute inset-x-0 top-1/2 mx-auto h-[420px] max-w-[900px] -translate-y-1/2 rounded-full opacity-50 blur-[120px]"
        style={{ background: "radial-gradient(closest-side, #ff6a3d55, #6b2fd633, transparent)" }}
      />
      <Reveal className="relative mx-auto flex max-w-[760px] flex-col items-center text-center">
        <GithubMark size={44} className="text-white" />
        <h2 className="mt-6 text-[40px] leading-[1.08] font-semibold tracking-display text-balance sm:text-[56px]">
          Free. Open source.
          <br />
          <span className="text-white/50">Yours to read and change.</span>
        </h2>
        <p className="mt-5 max-w-[560px] text-[19px] leading-snug text-white/60">
          mynotch is {site.license} licensed. Every line is on GitHub: read it, build it yourself, or help make it better.
        </p>
        <div className="mt-9 flex flex-col items-center gap-4 sm:flex-row">
          <StarButton />
          <AvailabilityBadge />
        </div>
      </Reveal>
    </section>
  );
}
