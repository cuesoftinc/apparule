import Link from "next/link";
import { useT } from "@/i18n/I18nProvider";

/** The strip a shared link shows to someone with no session: open it in the app. */
export function GetTheAppBanner() {
  const t = useT();
  return (
    <aside
      aria-label={t("Get the app")}
      className="mx-auto mb-4 flex max-w-[630px] items-center justify-between gap-3 rounded-card border border-border bg-surface px-4 py-3"
    >
      <span className="text-body text-text-1">
        {t("See more looks and try them on.")}
      </span>
      <Link
        href="/#get-the-app"
        className="cursor-pointer rounded-card bg-accent px-4 py-2 text-body font-semibold text-white"
      >
        {t("Get the App")}
      </Link>
    </aside>
  );
}
