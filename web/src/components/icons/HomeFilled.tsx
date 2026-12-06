// HomeFilled: the active Home glyph of the Web Rail and the phone tab bar
// (Figma icon "home-filled"): a solid house with the door cut out.
export function HomeFilled({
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
      fill="currentColor"
      aria-hidden
      className={className}
    >
      <path
        fillRule="evenodd"
        d="M10.3 2.7a2.8 2.8 0 0 1 3.4 0l6.8 5.4c.8.6 1.3 1.6 1.3 2.6V19a2.5 2.5 0 0 1-2.5 2.5h-3.7v-6.3a2.2 2.2 0 0 0-2.2-2.2h-2.8A2.2 2.2 0 0 0 8.4 15.2v6.3H4.7A2.5 2.5 0 0 1 2.2 19v-8.3c0-1 .5-2 1.3-2.6l6.8-5.4Z"
      />
    </svg>
  );
}
