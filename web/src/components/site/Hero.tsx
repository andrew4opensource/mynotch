"use client";

import { useRef } from "react";
import gsap from "gsap";
import { ScrollTrigger } from "gsap/ScrollTrigger";
import { useGSAP } from "@gsap/react";
import SplitText from "@/components/reactbits/SplitText";
import { Notch } from "@/components/notch/Notch";
import { Desktop, ScaledStage } from "@/components/notch/Stage";
import { useNotchDemo } from "@/components/notch/useNotchDemo";
import { site } from "@/lib/site";
import { ComingSoonBadge, StarButton } from "./Cta";

gsap.registerPlugin(ScrollTrigger, useGSAP);

const DEVICE_H = 560;
const NAV_CLEARANCE = 84;

export function Hero() {
  const root = useRef<HTMLElement>(null);
  const demo = useNotchDemo({ autoplayMusic: true });
  const { setOpen } = demo.actions;
  const openRef = useRef(false);

  useGSAP(
    () => {
      const sync = (value: boolean) => {
        if (openRef.current === value) return;
        openRef.current = value;
        setOpen(value);
      };
      const device = root.current!.querySelector<HTMLElement>(".hero-device")!;
      const deviceTop = () => device.getBoundingClientRect().top - root.current!.getBoundingClientRect().top - Number(gsap.getProperty(device, "y"));
      const mm = gsap.matchMedia();
      mm.add("(prefers-reduced-motion: no-preference)", () => {
        gsap.from(".hero-device-inner", { y: 80, opacity: 0, duration: 1.2, ease: "power3.out", delay: 0.3 });
        gsap.from(".hero-fade", { y: 16, opacity: 0, duration: 0.9, ease: "power2.out", stagger: 0.12, delay: 0.5 });
        const tl = gsap.timeline({
          scrollTrigger: {
            trigger: root.current,
            start: "top top",
            end: "+=110%",
            scrub: 0.6,
            pin: true,
            invalidateOnRefresh: true,
            onUpdate: (self) => sync(self.progress > 0.38),
          },
        });
        tl.to(".hero-copy", { y: -80, opacity: 0, ease: "none", duration: 0.45 }, 0)
          .fromTo(
            ".hero-device",
            { y: 0, scale: 0.94 },
            { y: () => -(deviceTop() - NAV_CLEARANCE), scale: 1, ease: "none", duration: 1 },
            0,
          )
          .fromTo(".hero-caption", { opacity: 0, y: 24 }, { opacity: 1, y: 0, ease: "none", duration: 0.3 }, 0.55);
      });
      mm.add("(prefers-reduced-motion: reduce)", () => sync(true));
      return () => mm.revert();
    },
    { scope: root },
  );

  return (
    <section ref={root} id="top" className="relative flex h-dvh min-h-[680px] flex-col items-center overflow-hidden pt-24">
      <div className="hero-copy relative z-10 flex flex-col items-center px-6 text-center">
        <ComingSoonBadge className="hero-fade" />
        <SplitText
          text={site.tagline}
          tag="h1"
          trigger="load"
          effect="blur"
          splitType="words"
          delay={90}
          className="mt-6 text-[44px] leading-[1.05] font-semibold tracking-display text-balance sm:text-[72px] md:text-[88px]"
        />
        <p className="hero-fade mt-5 max-w-[560px] text-[19px] leading-snug text-white/60 sm:text-[21px]">
          Approve Claude Code, see what&apos;s playing with live lyrics, and keep files close. All from the notch on your Mac.
        </p>
        <div className="hero-fade mt-8 flex items-center gap-4">
          <StarButton />
          <a href="#try" className="text-[15px] text-[#2997ff] hover:underline">
            Try it here ›
          </a>
        </div>
      </div>

      <div className="hero-device absolute inset-x-0 top-[470px] z-0 mx-auto w-[min(1180px,94vw)] origin-top sm:top-auto sm:bottom-0 sm:translate-y-[38%] [mask-image:linear-gradient(to_bottom,black_55%,transparent_96%)]">
        <div className="hero-device-inner rounded-t-[30px] bg-[#0d0d0f] p-[12px] pb-0 shadow-[0_0_0_1.5px_#2c2c30,0_-30px_120px_-40px_rgba(255,106,61,0.35)]">
          <ScaledStage height={DEVICE_H}>
            <Desktop height={DEVICE_H} radius={18} notch={<Notch demo={demo} interactive={false} />} />
          </ScaledStage>
        </div>
      </div>

      <p className="hero-caption pointer-events-none absolute inset-x-0 bottom-[12vh] z-10 px-6 text-center text-[28px] font-semibold tracking-display opacity-0 sm:text-[40px]">
        Everything is one hover away.
      </p>
    </section>
  );
}
