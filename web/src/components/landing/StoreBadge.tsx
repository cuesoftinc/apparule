// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import { N_, tNow } from "@/i18n/marker";
import clsx from "clsx";
import { ty } from "./landing-type";
import { landingAsset } from "@/lib/public-asset";
import { BADGE_FULL_WIDTH, BADGE_WIDTH } from "./small-variants";

// Official store badge artwork (Figma Store Badge; never recoloured or
// restyled). The app is not listed in either store yet, so a badge is a
// plain picture (no pointer, hover, press or focus) until its listing URL is
// set in STORE_URLS (gaps log: website-landing: store badges). With a URL it
// is a link whose hover, pressed and focus strokes are drawn outside the box
// (D7). Search and sharing do not wait for a listing (owner, 17 Dec 2026,
// superseding spec C85 decision 3): a store without a URL shows the Coming
// soon picture, never a dead link, while the other store stays a live link
// (StoreBadge.test.tsx).
export const STORE_URLS: Record<"appStore" | "googlePlay", string | null> = {
  appStore: null,
  googlePlay:
    "https://play.google.com/store/apps/details?id=io.cuesoft.apparule",
};

type Store = keyof typeof STORE_URLS;

const LABEL: Record<Store, string> = {
  appStore: N_("Download on the App Store"),
  googlePlay: N_("Get it on Google Play"),
};

function Artwork({ store }: { store: Store }) {
  if (store === "googlePlay") {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- official artwork, static file
      <img
        src={landingAsset("/landing/store/google-play.png")}
        srcSet={`${landingAsset(`/landing/store/google-play.w${BADGE_WIDTH}.webp`)} ${BADGE_WIDTH}w, ${landingAsset("/landing/store/google-play.png")} ${BADGE_FULL_WIDTH}w`}
        sizes="161px"
        alt=""
        width={161}
        height={48}
        draggable={false}
        className="block h-12 w-auto"
      />
    );
  }
  return (
    <span aria-hidden="true" className="relative block h-12 w-[143.6px]">
      {/* eslint-disable @next/next/no-img-element -- official artwork, static files */}
      <img
        data-image-size="static"
        src={landingAsset("/landing/store/apple-base.svg")}
        alt=""
        className="absolute inset-0 size-full"
        draggable={false}
      />
      <img
        data-image-size="static"
        src={landingAsset("/landing/store/apple-logo.svg")}
        alt=""
        className="absolute inset-[21.8%_76.86%_23.76%_8.33%] size-auto"
        style={{ width: "14.81%", height: "54.44%" }}
        draggable={false}
      />
      <img
        data-image-size="static"
        src={landingAsset("/landing/store/apple-store.svg")}
        alt=""
        className="absolute"
        style={{
          left: "28.77%",
          right: "8.5%",
          top: "44.68%",
          bottom: "16.27%",
          width: "62.73%",
          height: "39.05%",
        }}
        draggable={false}
      />
      <img
        data-image-size="static"
        src={landingAsset("/landing/store/apple-download.svg")}
        alt=""
        className="absolute"
        style={{
          left: "29.81%",
          right: "12.41%",
          top: "21.09%",
          bottom: "63.01%",
          width: "57.78%",
          height: "15.9%",
        }}
        draggable={false}
      />
      {/* eslint-enable @next/next/no-img-element */}
    </span>
  );
}

export function StoreBadge({
  store,
  className,
}: {
  store: Store;
  className?: string;
}) {
  const href = STORE_URLS[store];
  const frame = "inline-flex items-center rounded-lg";
  if (!href) {
    return (
      <span className={clsx("relative inline-flex", className)}>
        <span
          role="img"
          aria-disabled="true"
          tabIndex={0}
          aria-label={tNow("{store}, coming soon", { store: LABEL[store] })}
          data-display=""
          className={clsx(
            frame,
            "cursor-not-allowed",
            "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ln-accent",
          )}
        >
          <Artwork store={store} />
        </span>
        <span
          aria-hidden="true"
          className={clsx(
            ty("label"),
            "pointer-events-none absolute -end-2 -top-3 rounded-full border border-ln-line bg-ln-raised px-2 py-0.5 whitespace-nowrap",
          )}
        >
          {N_("Coming soon")}
        </span>
      </span>
    );
  }
  return (
    <a
      href={href}
      aria-label={LABEL[store]}
      className={clsx(
        frame,
        className,
        "cursor-pointer outline-offset-2",
        "hover:outline-2 hover:outline-ln-line-strong active:outline-2 active:outline-ln-text-2",
        "focus-visible:outline-2 focus-visible:outline-ln-accent",
      )}
    >
      <Artwork store={store} />
    </a>
  );
}

/** The two badges in one row, 12 apart on phones and 16 from 744 (P2); they wrap only where the row is narrower than both. */
export function StoreBadges({ className }: { className?: string }) {
  return (
    <div className={clsx("flex flex-wrap gap-4", className)}>
      <StoreBadge store="appStore" />
      <StoreBadge store="googlePlay" />
    </div>
  );
}
