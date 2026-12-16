import Image from "next/image";
import { DownloadButton } from "./Cta";

const LINKS = [
  { href: "#try", label: "Try" },
  { href: "#features", label: "Features" },
  { href: "#privacy", label: "Privacy" },
  { href: "#faq", label: "FAQ" },
];

export function Nav() {
  return (
    <header className="fixed inset-x-0 top-0 z-50 border-b border-white/[0.08] bg-black/70 backdrop-blur-xl backdrop-saturate-150">
      <nav className="mx-auto flex h-12 max-w-[1024px] items-center justify-between px-5">
        <a href="#top" className="flex items-center gap-2 text-[17px] font-semibold tracking-tight">
          <Image src="/mynotch-logo.svg" alt="" width={24} height={24} className="rounded-[6px]" />
          mynotch
        </a>
        <div className="flex items-center gap-6">
          <ul className="hidden items-center gap-6 text-[13px] text-white/70 sm:flex">
            {LINKS.map((l) => (
              <li key={l.href}>
                <a href={l.href} className="transition-colors hover:text-white">
                  {l.label}
                </a>
              </li>
            ))}
          </ul>
          <DownloadButton size="sm" />
        </div>
      </nav>
    </header>
  );
}
