// Glyphs the icon set has no part for.

/** A clothes hanger (the designer upsell). */
export function Hanger({
  size = 24,
  className,
}: {
  size?: number;
  className?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden
      className={className}
    >
      <path d="M12 8.5V7.4a2.2 2.2 0 1 1 2.2 2.2" />
      <path d="M12 8.5 3.6 15a1.2 1.2 0 0 0 .7 2.2h15.4a1.2 1.2 0 0 0 .7-2.2L12 8.5Z" />
    </svg>
  );
}
