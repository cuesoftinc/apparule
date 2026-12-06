// Hanger glyph (the phone Action Rail's Save): lucide has no hanger.
import type { SVGProps } from "react";

export function HangerIcon({
  filled = false,
  ...rest
}: SVGProps<SVGSVGElement> & { filled?: boolean }) {
  return (
    <svg
      viewBox="0 0 24 24"
      width={22}
      height={22}
      fill={filled ? "currentColor" : "none"}
      stroke="currentColor"
      strokeWidth={1.75}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      {...rest}
    >
      <path d="M12 8V6.5a2.5 2.5 0 1 1 2.5 2.5" />
      <path d="M12 8 3.2 14.6a1.4 1.4 0 0 0 .85 2.5h15.9a1.4 1.4 0 0 0 .85-2.5L12 8Z" />
    </svg>
  );
}
