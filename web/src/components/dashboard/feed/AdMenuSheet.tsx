"use client";

// The menu of a sponsored post (the phone app's Ad menu): Why You See This Ad,
// Hide This Ad and Report Ad.
import { Pressable } from "@/components/ui/Pressable";
import { useEffect, useState } from "react";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { Skeleton } from "@/components/ui/Skeleton";
import { adsRepo } from "@/models/repositories/ads-repo";
import { ReportDialog } from "../safety/ReportDialog";
import { useToasts } from "../toast-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface AdTarget {
  serveId: string;
  advertiser: string;
}

type Step = "menu" | "why" | "report";

function Reasons({ serveId }: { serveId: string }) {
  const t = useT();
  const [reasons, setReasons] = useState<string[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let cancelled = false;
    adsRepo.why(serveId).then(
      (r) => {
        if (!cancelled) setReasons(r.reasons);
      },
      () => {
        if (!cancelled) setFailed(true);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [serveId, attempt]);
  if (failed) {
    return (
      <div className="flex flex-col items-start gap-2 px-4 py-3">
        <p className="text-body text-text-2">
          {t("Couldn't load this. Try again in a moment.")}
        </p>
        <Pressable
          type="button"
          className="cursor-pointer text-body font-semibold text-accent-text hover:underline"
          onClick={() => {
            setFailed(false);
            setAttempt((n) => n + 1);
          }}
        >
          {t("Try Again")}
        </Pressable>
      </div>
    );
  }
  if (reasons === null) {
    return (
      <div aria-busy="true" className="flex flex-col gap-3 px-4 py-3">
        <Skeleton kind="line" className="h-5" />
        <Skeleton kind="line" className="h-5" />
      </div>
    );
  }
  return (
    <ul className="flex flex-col gap-3 px-4 py-3" data-testid="ad-reasons">
      {reasons.map((reason) => (
        <li key={reason} className="text-body text-text">
          {reason}
        </li>
      ))}
    </ul>
  );
}

export function AdMenuSheet({
  target,
  startAt = "menu",
  onOpenChange,
  onHidden,
}: {
  target: AdTarget | null;
  /** Where the sheet opens: the menu, or straight to Why You See This Ad. */
  startAt?: "menu" | "why";
  onOpenChange: (open: boolean) => void;
  /** The ad was hidden: its card leaves the list. */
  onHidden?: (serveId: string) => void;
}) {
  const t = useT();
  const { showToast } = useToasts();
  const [step, setStep] = useState<Step>("menu");
  const [reporting, setReporting] = useState<AdTarget | null>(null);
  const [openedFor, setOpenedFor] = useState<AdTarget | null>(null);
  // A sheet opened for a new ad starts where it was asked to.
  if (target !== openedFor) {
    setOpenedFor(target);
    if (target) setStep(startAt);
  }

  const close = () => {
    onOpenChange(false);
    setStep("menu");
  };

  const hide = async () => {
    if (!target) return;
    const { serveId } = target;
    close();
    try {
      await adsRepo.hide(serveId);
      onHidden?.(serveId);
      showToast({
        kind: "success",
        message: N_("Ad hidden. You will not see it again."),
      });
    } catch {
      showToast({
        kind: "error",
        message: N_("Could not hide this ad. Try again."),
      });
    }
  };

  return (
    <>
      <Sheet
        open={target !== null}
        onOpenChange={(open) => {
          if (!open) close();
        }}
        title={step === "why" ? t("Why You See This Ad") : t("Ad")}
        size="compact"
      >
        {step === "why" && target ? (
          <div>
            <p className="px-4 pt-2 text-body font-semibold text-text">
              {target.advertiser}
            </p>
            <Reasons serveId={target.serveId} />
          </div>
        ) : (
          <div role="menu" aria-label={t("Ad")}>
            <MenuItem
              label={t("Why Am I Seeing This")}
              onSelect={() => setStep("why")}
            />
            <MenuItem label={t("Hide This Ad")} onSelect={() => void hide()} />
            <MenuItem
              label={t("Report Ad")}
              destructive
              onSelect={() => {
                setReporting(target);
                close();
              }}
            />
          </div>
        )}
      </Sheet>
      {reporting ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReporting(null);
          }}
          subject={{ kind: "ad", id: reporting.serveId }}
        />
      ) : null}
    </>
  );
}
