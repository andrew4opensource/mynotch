import Image from "next/image";
import { site } from "@/lib/site";

export function Footer() {
  return (
    <footer className="border-t border-white/[0.08] bg-black px-5 py-10 text-[12px] text-white/45">
      <div className="mx-auto flex max-w-[1024px] flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-2">
          <Image src="/mynotch-logo.svg" alt="" width={20} height={20} className="rounded-[5px]" />
          <span className="text-white/70">mynotch</span>
          <span>· {site.license} License</span>
        </div>
        <p>Not affiliated with Apple, Anthropic, OpenAI, Google or OpenCode. Mac and macOS are trademarks of Apple Inc.</p>
        <a href={site.githubUrl} target="_blank" rel="noreferrer" className="hover:text-white">
          GitHub
        </a>
      </div>
    </footer>
  );
}
