// ui-standard: px-locked (the screen is drawn in the phone's own 393 px grid)
import { tNow } from "@/i18n/marker";
import { CLIP_THEMES } from "../landing-clips";
import "./capture-screen.css";
import { landingAsset } from "@/lib/landing-asset";

export type CapturePose = "front" | "side";

/** The photo of each pose and theme: the body with the outline guide traced from its own silhouette, no text on it. */
export const capturePhoto = (
  pose: CapturePose,
  theme: (typeof CLIP_THEMES)[number],
) => landingAsset(`/landing/capture-${pose}-${theme}.w632.webp`);

// The app's Body Capture screen, drawn from its own words: the front photo
// first, then the side photo. The words come from the catalog, so every
// language follows; only the photo and its outline are a picture.
export function CaptureScreen({
  pose,
  load = true,
}: {
  pose: CapturePose;
  /** False holds the pictures back until the walk is near. */
  load?: boolean;
}) {
  const side = pose === "side";
  const tips = [
    tNow("Stand 2–3 m away"),
    side ? tNow("Arms slightly forward") : tNow("Arms slightly out"),
    tNow("Wear fitted clothes"),
    tNow("Use a plain wall"),
  ];
  return (
    <div className="cs-box" data-cap={pose}>
      <div className="cs">
        <div className="cs-status" aria-hidden="true">
          <span>9:41</span>
          <svg viewBox="0 0 68 12" width="68" height="12" fill="currentColor">
            <rect x="0" y="8" width="3" height="4" rx="1" />
            <rect x="5" y="5.5" width="3" height="6.5" rx="1" />
            <rect x="10" y="3" width="3" height="9" rx="1" />
            <rect x="15" y="0" width="3" height="12" rx="1" />
            <path d="M30 3.2c2.3 0 4.3.9 5.9 2.4l-1.2 1.3A6.7 6.7 0 0 0 30 4.9c-1.8 0-3.4.7-4.7 2l-1.2-1.3a8.4 8.4 0 0 1 5.9-2.4Zm0 3.4c1.4 0 2.6.5 3.6 1.5l-1.2 1.3a3.3 3.3 0 0 0-4.8 0l-1.2-1.3c1-1 2.2-1.5 3.6-1.5Zm0 3.4 1.5 1.6h-3L30 10Z" />
            <rect x="42" y="0.5" width="22" height="11" rx="3.5" />
            <rect x="65" y="4" width="1.6" height="4" rx="0.8" />
          </svg>
        </div>
        <div className="cs-bar">
          <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true">
            <path
              d="M15 5 8 12l7 7"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.8"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
          <b>{tNow("Body Capture")}</b>
          <span className="cs-help">{tNow("Help")}</span>
        </div>
        <div className="cs-progress" aria-hidden="true">
          <i />
          <i />
        </div>
        <p className="cs-step">
          {side
            ? tNow("Step 1 of 2 · Side Photo")
            : tNow("Step 1 of 2 · Front Photo")}
        </p>
        <div className="cs-card">
          {CLIP_THEMES.map((theme) => (
            <span key={theme} data-ln-theme={theme} className="cs-photo">
              {/* eslint-disable-next-line @next/next/no-img-element -- a static picture of the capture frame */}
              <img
                src={load ? capturePhoto(pose, theme) : undefined}
                width={632}
                height={808}
                alt=""
                loading="lazy"
                decoding="async"
                draggable={false}
              />
            </span>
          ))}
          <em className="cs-chip cs-chip-top">
            {side
              ? tNow("Turn your right side to the camera")
              : tNow("Fit your whole body in the outline")}
          </em>
          <em className="cs-chip cs-chip-ready">
            <svg viewBox="0 0 16 16" width="12" height="12" aria-hidden="true">
              <path
                d="m3.5 8.5 3 3 6-7"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
            {tNow("Ready to Capture")}
          </em>
        </div>
        <ol className="cs-tips">
          {tips.map((tip, i) => (
            <li key={i}>
              <b>{i + 1}</b>
              {tip}
            </li>
          ))}
        </ol>
        <div className="cs-foot">
          <div className="cs-height">
            <span>{tNow("Your Height")}</span>
            <p aria-hidden="true">
              <u>5</u>
              <small>{tNow("ft")}</small>
              <u>6</u>
              <small>{tNow("in")}</small>
            </p>
          </div>
          <i className="cs-shutter" aria-hidden="true" />
          <span className="cs-timer">{tNow("Timer 5s")}</span>
        </div>
      </div>
    </div>
  );
}
