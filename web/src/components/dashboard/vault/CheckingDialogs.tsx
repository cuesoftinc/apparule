"use client";

// Progress and failure cards of Figma file A, Web pages 07: "Checking Your
// Photos" while the pipeline reads them (and while the safety check starts),
// and the card for photos that were not measured, one per reason.
import {
  CircleAlert,
  CirclePause,
  Clock,
  CloudOff,
  ImageOff,
  ScanEye,
  Ruler,
  ServerCrash,
  ShieldAlert,
} from "lucide-react";
import type { LucideIcon } from "lucide-react";
import { useEffect, useState } from "react";
import type { CaptureProblem } from "@/controllers/use-capture";
import { CAPABILITY_COPY } from "@/models/entities/capabilities";
import { Button, ButtonLink } from "@/components/ui/Button";
import { VaultDialog } from "./VaultDialog";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

export function CheckingDialog({
  open,
  onOpenChange,
  previewUrl,
  safetyStarting = false,
  who,
}: {
  /** The client's first name when a designer captures for them. */
  who?: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  previewUrl: string | null;
  /** The safety check is starting after a quiet spell; the photos are sent again. */
  safetyStarting?: boolean;
}) {
  const t = useT();
  // The bar eases toward 90 percent while the photos are read.
  const [grown, setGrown] = useState(false);
  useEffect(() => {
    if (!open) return;
    const id = window.setTimeout(() => setGrown(true), 30);
    return () => {
      window.clearTimeout(id);
      setGrown(false);
    };
  }, [open]);

  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={
        who
          ? t("Checking {who}’s Photos", { who: who })
          : t("Checking Your Photos")
      }
      size="lg"
      testId="checking-dialog"
    >
      <div
        role="status"
        aria-live="polite"
        data-testid="capture-processing"
        className="flex items-center gap-4 p-6"
      >
        <div className="size-[68px] shrink-0 overflow-hidden rounded-card bg-border/40">
          {previewUrl ? (
            // eslint-disable-next-line @next/next/no-img-element -- local object URL preview
            <img src={previewUrl} alt="" className="size-full object-cover" />
          ) : null}
        </div>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <span className="text-body font-semibold text-text">
            {safetyStarting
              ? t("Starting the safety check")
              : who
                ? t("Checking {who}’s photos", { who: who })
                : t("Checking your photos")}
          </span>
          <span
            className="text-caption text-text-2"
            data-testid="capture-processing-detail"
          >
            {safetyStarting
              ? t(
                  who
                    ? "It starts up after a quiet spell, which can take up to two minutes. We send {who}’s photos again as soon as it answers."
                    : "It starts up after a quiet spell, which can take up to two minutes. We send your photos again as soon as it answers.",
                  { who: who ?? "" },
                )
              : t("Checking it follows our rules")}
          </span>
          <div
            aria-hidden
            className="mt-1 h-1 w-full overflow-hidden rounded-pill bg-border"
          >
            <div
              className="h-full rounded-pill bg-accent-start transition-[width] duration-[1800ms] ease-out motion-reduce:transition-none"
              style={{ width: grown ? "90%" : "8%" }}
            />
          </div>
        </div>
      </div>
    </VaultDialog>
  );
}

type ProblemCopy = {
  icon: LucideIcon;
  title: string;
  body: string;
  retry: boolean;
};

/** "your" for a person's own capture, "Name’s" or "their" for a client's. */
function problemCopy(
  kind: CaptureProblem["kind"],
  who: string | undefined,
): ProblemCopy {
  const base = PROBLEM_COPY[kind];
  if (!who) return base;
  const swaps: Partial<Record<CaptureProblem["kind"], Partial<ProblemCopy>>> = {
    network: { title: tNow("Couldn’t upload {name}’s photos", { name: who }) },
    measuring: {
      title: tNow("Couldn’t measure {name}’s photos", { name: who }),
      body: tNow(
        "{name}’s photos uploaded, but measuring them didn’t finish. Try Again sends them for a new reading.",
        { name: who },
      ),
    },
    results_unreachable: {
      title: tNow("Couldn’t get {name}’s results", { name: who }),
      body: tNow(
        "{name}’s photos uploaded, but the connection dropped while they were measured. Check your connection and try again.",
        { name: who },
      ),
    },
    server: {
      body: tNow(
        "{name}’s photos weren’t measured. Try again in a moment, or enter their measurements by hand.",
        { name: who },
      ),
    },
    safety_unavailable: {
      body: N_(
        "We waited for it, and nothing was stored. Try again in a few minutes, or enter their measurements by hand.",
      ),
    },
  };
  return { ...base, ...swaps[kind] };
}

const PROBLEM_COPY: Record<CaptureProblem["kind"], ProblemCopy> = {
  network: {
    icon: CircleAlert,
    title: N_("Couldn’t upload your photos"),
    body: N_(
      "Check your connection and try again. Try Again sends the same two photos.",
    ),
    retry: true,
  },
  measuring: {
    icon: Ruler,
    title: N_("Couldn’t measure your photos"),
    body: N_(
      "Your photos uploaded, but measuring them didn’t finish. Try Again sends them for a new reading.",
    ),
    retry: true,
  },
  results_unreachable: {
    icon: CloudOff,
    title: N_("Couldn’t get your results"),
    body: N_(
      "Your photos uploaded, but the connection dropped while they were measured. Check your connection and try again.",
    ),
    retry: true,
  },
  server: {
    icon: ServerCrash,
    title: N_("Something went wrong"),
    body: N_(
      "Your photos weren’t measured. Try again in a moment, or enter your measurements by hand.",
    ),
    retry: true,
  },
  safety_unavailable: {
    icon: ShieldAlert,
    title: N_("The safety check isn’t answering"),
    body: N_(
      "We waited for it, and nothing was stored. Try again in a few minutes, or enter your measurements by hand.",
    ),
    retry: true,
  },
  paused: {
    icon: CirclePause,
    title: N_("Photo uploads are paused"),
    body: "",
    retry: false,
  },
  limited: {
    icon: Clock,
    title: N_("You’ve reached the photo limit"),
    body: "",
    retry: false,
  },
  uploads_off: {
    icon: ImageOff,
    title: CAPABILITY_COPY.uploads_images.title,
    body: CAPABILITY_COPY.uploads_images.body,
    retry: false,
  },
  photo_processing_off: {
    icon: ScanEye,
    title: N_("Photo processing is off"),
    body: N_(
      "Turn on photo processing in Privacy and Consent to measure by camera, or enter your measurements by hand.",
    ),
    retry: false,
  },
};

/** Where the photo-processing switch lives (settings-nav.ts). */
const PRIVACY_HREF = "/dashboard/settings/privacy";

export function UploadErrorDialog({
  open,
  onOpenChange,
  problem,
  onRetry,
  onEnterManually,
  who,
}: {
  /** The client's first name when a designer captures for them. */
  who?: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  problem: CaptureProblem;
  onRetry: () => void;
  onEnterManually: () => void;
}) {
  const t = useT();
  const copy = problemCopy(problem.kind, who);
  const Icon = copy.icon;
  // A pause or a limit names its own end: its sentence is shown as given.
  const body =
    problem.kind === "paused" || problem.kind === "limited"
      ? problem.message
      : copy.body;
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={t("Upload Two Photos")}
      size="lg"
      testId="upload-error-dialog"
    >
      <div
        role="alert"
        data-problem={problem.kind}
        className="flex flex-col items-center gap-2 px-10 py-10 text-center"
      >
        <span
          aria-hidden
          className="mb-2 grid size-[60px] place-items-center rounded-pill bg-border/30 text-error"
        >
          <Icon size={28} />
        </span>
        <h3 className="text-body-lg font-semibold text-text">{copy.title}</h3>
        <p className="max-w-[320px] text-body text-text-2">{body}</p>
        <div className="mt-3 flex flex-wrap justify-center gap-3">
          {copy.retry ? (
            <Button kind="primary" onClick={onRetry}>
              {t("Try Again")}
            </Button>
          ) : null}
          {problem.kind === "photo_processing_off" ? (
            <ButtonLink kind="primary" href={PRIVACY_HREF}>
              {t("Privacy and Consent")}
            </ButtonLink>
          ) : null}
          <Button
            kind={
              copy.retry || problem.kind === "photo_processing_off"
                ? "secondary"
                : "primary"
            }
            onClick={onEnterManually}
          >
            {t("Enter Manually")}
          </Button>
        </div>
      </div>
    </VaultDialog>
  );
}
