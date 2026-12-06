import clsx from "clsx";
import {
  PHONE_SIZE,
  PHONE_THEMES,
  PHONE_WIDTHS,
  type PhoneScreen as PhoneScreenName,
} from "./landing-pictures";

interface PhoneScreenProps {
  screen: PhoneScreenName;
  /** What the screen shows, read out for people who cannot see it. */
  alt: string;
  /** The `sizes` attribute: how wide the phone is laid out. */
  sizes: string;
  className?: string;
}

// A phone of the app (Figma component Phone Mockup): the bezel and the real
// screen in one picture per theme. Both themes are in the markup and CSS
// shows the one that matches the page theme, so the first paint is right and
// the hidden one is never fetched (lazy images that are not displayed wait).
export function PhoneScreen({
  screen,
  alt,
  sizes,
  className,
}: PhoneScreenProps) {
  const [width, height] = PHONE_SIZE;
  return (
    <>
      {PHONE_THEMES.map((theme) => (
        // eslint-disable-next-line @next/next/no-img-element -- static host, no optimizer: variants are generated ahead
        <img
          key={theme}
          src={`/landing/phone-${screen}-${theme}.w822.webp`}
          srcSet={PHONE_WIDTHS.map(
            (w) => `/landing/phone-${screen}-${theme}.w${w}.webp ${w}w`,
          ).join(", ")}
          sizes={sizes}
          width={width}
          height={height}
          alt={alt}
          loading="lazy"
          decoding="async"
          draggable={false}
          data-phone-theme={theme}
          className={clsx("landing-phone block h-auto w-full", className)}
        />
      ))}
    </>
  );
}
