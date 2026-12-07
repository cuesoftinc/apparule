// The menu glyph of the Figma action set (Menu, 24 px, 1.75 stroke): a long
// bar over a short one, both starting on the left.
export function MenuGlyph({ size = 24 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden
    >
      <path d="M4 8H20M4 15H14" />
    </svg>
  );
}
