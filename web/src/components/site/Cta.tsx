import { Download, Star } from "lucide-react";
import { Button } from "@/components/ui/button";
import { GithubMark } from "@/components/notch/brand";
import { site } from "@/lib/site";

export function AvailabilityBadge({ className }: { className?: string }) {
  return (
    <span
      className={`inline-flex items-center gap-2 rounded-full border border-white/15 bg-white/[0.06] px-3 py-1 text-[13px] font-medium text-white/80 ${className ?? ""}`}
    >
      <span className="relative flex size-2">
        <span className="absolute inline-flex size-full animate-ping rounded-full bg-[#ff6a3d] opacity-60" />
        <span className="relative inline-flex size-2 rounded-full bg-[#ff6a3d]" />
      </span>
      {site.status} for {site.requirements}
    </span>
  );
}

export function DownloadButton({ size = "lg" }: { size?: "lg" | "sm" }) {
  const big = size === "lg";
  return (
    <Button
      asChild
      className={`rounded-full bg-white font-medium text-black hover:bg-white/85 ${big ? "h-11 gap-2 px-6 text-[15px]" : "h-8 gap-1.5 px-3.5 text-[13px]"}`}
    >
      <a href={site.downloadUrl}>
        <Download size={big ? 17 : 14} />
        Download for Mac
      </a>
    </Button>
  );
}

export function StarButton({ size = "lg" }: { size?: "lg" | "sm" }) {
  const big = size === "lg";
  return (
    <Button
      asChild
      className={`rounded-full bg-white font-medium text-black hover:bg-white/85 ${big ? "h-11 gap-2 px-6 text-[15px]" : "h-8 gap-1.5 px-3.5 text-[13px]"}`}
    >
      <a href={site.githubUrl} target="_blank" rel="noreferrer">
        <GithubMark size={big ? 17 : 14} />
        Star on GitHub
        {big && <Star size={15} className="text-black/50" />}
      </a>
    </Button>
  );
}
