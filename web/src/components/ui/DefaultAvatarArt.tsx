// The picture shown for a person with no profile photo: a neutral head and
// shoulders on a soft disc, the way Instagram does it. Drawn here as our own
// vector in palette tokens (disc: border, figure: text-2), so Light and Dark
// follow the theme. The same geometry is in mobile `default_avatar.dart`.
import clsx from "clsx";

export function DefaultAvatarArt({ className }: { className?: string }) {
  return (
    <svg
      aria-hidden="true"
      focusable="false"
      data-default-avatar=""
      viewBox="0 0 100 100"
      className={clsx("block size-full", className)}
    >
      <defs>
        <clipPath id="default-avatar-disc">
          <circle cx="50" cy="50" r="50" />
        </clipPath>
      </defs>
      <circle cx="50" cy="50" r="50" className="fill-border" />
      <g
        clipPath="url(#default-avatar-disc)"
        className="fill-text-2"
        fillOpacity={0.7}
      >
        <circle cx="50" cy="41" r="20" />
        <circle cx="50" cy="107" r="41" />
      </g>
    </svg>
  );
}
