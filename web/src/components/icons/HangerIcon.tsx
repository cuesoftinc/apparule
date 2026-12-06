// The Save glyph of the Figma action set: a clothes hanger (Icon master, 24 px,
// 1.75 stroke). Filled when the look is saved.
export function HangerIcon({
  size = 24,
  filled = false,
  className,
}: {
  size?: number;
  filled?: boolean;
  className?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={filled ? "currentColor" : "none"}
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden
      className={className}
    >
      <path d="M12 8V6.6C12.4549 6.6 12.8996 6.46511 13.2778 6.21238C13.656 5.95965 13.9508 5.60044 14.1249 5.18017C14.299 4.7599 14.3446 4.29745 14.2558 3.85129C14.1671 3.40514 13.948 2.99532 13.6263 2.67365C13.3047 2.35199 12.8949 2.13294 12.4487 2.04419C12.0026 1.95545 11.5401 2.001 11.1198 2.17508C10.6996 2.34916 10.3403 2.64396 10.0876 3.02219C9.83489 3.40042 9.7 3.8451 9.7 4.3M12 8L20.4 14.2C20.6248 14.3764 20.7903 14.6173 20.8742 14.8905C20.9581 15.1637 20.9563 15.456 20.8692 15.7282C20.7821 16.0003 20.6139 16.2393 20.387 16.413C20.1601 16.5868 19.8855 16.6869 19.6 16.7H4.4C4.11454 16.6869 3.83992 16.5868 3.61303 16.413C3.38615 16.2393 3.21785 16.0003 3.13076 15.7282C3.04367 15.456 3.04195 15.1637 3.12583 14.8905C3.20971 14.6173 3.37517 14.3764 3.6 14.2L12 8Z" />
    </svg>
  );
}
