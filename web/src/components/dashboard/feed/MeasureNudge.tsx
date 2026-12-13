"use client";

// R7: the quiet card on the Home feed for someone with no measurements. It
// shows only once the vault has loaded empty, opens the Measure tab's capture
// options and can be dismissed.
import { useRouter } from "next/navigation";
import { Banner } from "@/components/ui/Banner";
import { useT } from "@/i18n/I18nProvider";

export function MeasureNudge({
  loaded,
  measured,
}: {
  /** The vault has been read. */
  loaded: boolean;
  /** The vault holds at least one complete session. */
  measured: boolean;
}) {
  const t = useT();
  const router = useRouter();
  if (!loaded || measured) return null;
  return (
    <Banner
      dismissable
      actionLabel={t("Measure Now")}
      onAction={() => router.push("/dashboard/measure?capture=1")}
      className="mx-4 lg:mx-0"
    >
      {t("Measure once and every look can be made to fit you.")}
    </Banner>
  );
}
