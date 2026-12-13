import clsx from "clsx";
import { Check } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";

// Figma "Caught Up Divider": hairline · violet check in a tint circle ·
// hairline, then "You're all caught up" and the window that was seen.
export function CaughtUpDivider({ className }: { className?: string }) {
  const t = useT();
  return (
    <div
      data-testid="caught-up"
      className={clsx("flex flex-col items-center gap-2 py-6", className)}
    >
      <div className="flex w-full items-center gap-0">
        <span className="h-px flex-1 bg-border" />
        <span className="mx-0 grid size-10 place-items-center rounded-pill bg-accent-tint text-accent">
          <Check size={18} aria-hidden />
        </span>
        <span className="h-px flex-1 bg-border" />
      </div>
      <p className="font-display text-body font-semibold text-text">
        {t("You're all caught up")}
      </p>
      <p className="text-micro text-text-2">
        {t("You've seen every new look from the past 2 days.")}
      </p>
    </div>
  );
}
