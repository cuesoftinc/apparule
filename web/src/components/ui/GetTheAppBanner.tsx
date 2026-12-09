import Link from "next/link";

/** The strip a shared link shows to someone with no session: open it in the app. */
export function GetTheAppBanner() {
  return (
    <aside
      aria-label="Get the app"
      className="mx-auto mb-4 flex max-w-[630px] items-center justify-between gap-3 rounded-card border border-border bg-surface px-4 py-3"
    >
      <span className="text-body text-text-1">
        See more looks and try them on.
      </span>
      <Link
        href="/#get-the-app"
        className="cursor-pointer rounded-full bg-accent px-4 py-2 text-body font-medium text-white"
      >
        Get the App
      </Link>
    </aside>
  );
}
