import type { CSSProperties, HTMLAttributes, ReactNode } from "react";

export const SPRING = "420ms cubic-bezier(0.32, 1.22, 0.52, 1)";

type Props = HTMLAttributes<HTMLDivElement> & {
  width: number;
  height: number;
  top: number;
  bottom: number;
  children?: ReactNode;
};

// Mirrors NotchShape.swift: full-width top edge, concave shoulders of radius `top`, convex bottom corners of radius `bottom`.
export function NotchShell({ width, height, top, bottom, children, style, className, ...rest }: Props) {
  const t: CSSProperties = { transition: `width ${SPRING}, height ${SPRING}, left ${SPRING}, right ${SPRING}, border-radius ${SPRING}` };
  return (
    <div
      className={`relative ${className ?? ""}`}
      style={{ width, height, ...t, ...style }}
      {...rest}
    >
      <span
        aria-hidden
        className="absolute top-0 left-0"
        style={{
          ...t,
          width: top,
          height: top,
          background: `radial-gradient(circle at 0 100%, transparent ${top - 0.5}px, #000 ${top}px)`,
        }}
      />
      <span
        aria-hidden
        className="absolute top-0 right-0"
        style={{
          ...t,
          width: top,
          height: top,
          background: `radial-gradient(circle at 100% 100%, transparent ${top - 0.5}px, #000 ${top}px)`,
        }}
      />
      <div
        className="absolute top-0 bottom-0 overflow-hidden bg-black"
        style={{ ...t, left: top, right: top, borderBottomLeftRadius: bottom, borderBottomRightRadius: bottom }}
      >
        {children}
      </div>
    </div>
  );
}
