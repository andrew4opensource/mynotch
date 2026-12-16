import { siApplemusic, siClaude, siGithub, siSpotify, type SimpleIcon } from "simple-icons";

type BrandProps = { size?: number; className?: string };

function Mark({ icon, size = 16, className, color }: BrandProps & { icon: SimpleIcon; color?: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={size}
      height={size}
      className={className}
      fill={color ?? `#${icon.hex}`}
      role="img"
      aria-label={icon.title}
    >
      <path d={icon.path} />
    </svg>
  );
}

export const ClaudeMark = (p: BrandProps) => <Mark icon={siClaude} {...p} />;
export const SpotifyMark = (p: BrandProps) => <Mark icon={siSpotify} {...p} />;
export const GithubMark = (p: BrandProps) => <Mark icon={siGithub} color="currentColor" {...p} />;

export function AppleMusicTile({ size = 18, className }: BrandProps) {
  return (
    <span
      className={`grid place-items-center ${className ?? ""}`}
      style={{
        width: size,
        height: size,
        borderRadius: size * 0.24,
        background: "linear-gradient(180deg,#fd5b70,#fa233b)",
      }}
    >
      <Mark icon={siApplemusic} size={size * 0.62} color="#fff" />
    </span>
  );
}

export function ClaudeTile({ size = 18, className }: BrandProps) {
  return (
    <span
      className={`grid place-items-center ${className ?? ""}`}
      style={{ width: size, height: size, borderRadius: size * 0.24, background: "#d97757" }}
    >
      <Mark icon={siClaude} size={size * 0.68} color="#fff" />
    </span>
  );
}

export function SpotifyTile({ size = 18, className }: BrandProps) {
  return (
    <span
      className={`grid place-items-center ${className ?? ""}`}
      style={{ width: size, height: size, borderRadius: "50%", background: "#000" }}
    >
      <Mark icon={siSpotify} size={size} />
    </span>
  );
}
