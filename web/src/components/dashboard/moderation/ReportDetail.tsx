"use client";

// The open report (Figma Web 12): the reported look, the reporter context,
// Hide, Suspend and Dismiss, then the audit trail. Once answered the buttons
// give way to what was done.
import clsx from "clsx";
import { Check, User } from "lucide-react";
import Image from "next/image";
import { useState, type ReactNode } from "react";
import { formatMoney } from "@/lib/format";
import type { ModerationAction, Report } from "@/models";
import { DialogAction } from "../vault/DialogAction";
import {
  aftermath,
  auditTrail,
  authorLabel,
  authorLine,
  detailHeading,
  reasonLine,
  reporterLine,
} from "./labels";

function SectionTitle({ children }: { children: ReactNode }) {
  return (
    <h2 className="px-4 pb-2.5 pt-5 text-body font-semibold text-text">
      {children}
    </h2>
  );
}

function ContextRow({ title, body }: { title: string; body: string }) {
  return (
    <div className="flex min-h-[68px] items-center gap-3.5 px-4">
      <User
        size={24}
        strokeWidth={1.5}
        aria-hidden
        className="shrink-0 text-text"
      />
      <div className="flex min-w-0 flex-col gap-[3px]">
        <p className="text-body text-text">{title}</p>
        <p className="text-micro text-text-2">{body}</p>
      </div>
    </div>
  );
}

function Subject({ report }: { report: Report }) {
  const p = report.subject_preview;
  const name = p.author_display_name ?? p.author_username ?? "Unknown";
  if (p.thumb_url) {
    const price =
      p.price_cents != null && p.currency
        ? formatMoney(p.price_cents, p.currency)
        : null;
    return (
      <figure
        data-testid="report-subject"
        className="relative mx-4 mb-[7px] mt-[15px] h-80 w-[180px] overflow-hidden rounded-[20px] bg-immersive text-on-media"
      >
        <Image
          src={p.thumb_url}
          alt={p.text}
          fill
          sizes="180px"
          className="object-cover"
        />
        <span
          aria-hidden
          className="absolute inset-0 bg-gradient-to-b from-black/45 via-transparent via-45% to-black/70"
        />
        <figcaption className="absolute inset-0 flex flex-col justify-between p-3">
          <span className="flex items-center gap-2 text-micro font-semibold">
            <span
              aria-hidden
              className="grid size-6 shrink-0 place-items-center rounded-pill bg-brand-mark text-micro font-semibold uppercase text-on-accent ring-1 ring-on-media"
            >
              {name.slice(0, 1)}
            </span>
            <span className="truncate">
              {name}
              {p.author_city ? ` · ${p.author_city}` : ""}
            </span>
          </span>
          <span className="flex flex-col gap-1">
            {p.subject_title ? (
              <span className="text-body font-semibold">{p.subject_title}</span>
            ) : null}
            <span className="flex items-center gap-2">
              {price ? (
                <span className="tnum text-micro font-semibold">{price}</span>
              ) : null}
              {p.fits_you ? (
                <span className="inline-flex h-6 items-center gap-1 rounded-pill bg-fits-tint px-2 text-micro font-semibold text-success-text">
                  <Check size={12} aria-hidden />
                  Fits You
                </span>
              ) : null}
            </span>
          </span>
        </figcaption>
      </figure>
    );
  }
  return (
    <blockquote
      data-testid="report-subject"
      className="mx-4 mb-[7px] mt-[15px] max-w-[360px] rounded-card bg-raised px-4 py-3"
    >
      <p className="text-body text-text">{p.text}</p>
      {p.author_username ? (
        <footer className="pt-1 text-micro text-text-2">
          @{p.author_username}
        </footer>
      ) : null}
    </blockquote>
  );
}

function actionsFor(report: Report): {
  hide: string | null;
  hideAction: ModerationAction | null;
} {
  switch (report.subject_kind) {
    case "post":
    case "reel":
      return { hide: "Hide Post", hideAction: "hide_post" };
    case "comment":
      return { hide: "Hide Comment", hideAction: "hide_post" };
    case "story":
      return { hide: "Hide Story", hideAction: "hide_story" };
    default:
      return { hide: null, hideAction: null };
  }
}

export function ReportDetail({
  report,
  onAct,
}: {
  report: Report;
  onAct: (action: ModerationAction) => Promise<unknown>;
}) {
  const [pending, setPending] = useState<ModerationAction | null>(null);
  const { hide, hideAction } = actionsFor(report);
  const open = report.status === "open";

  const run = async (action: ModerationAction) => {
    if (pending) return;
    setPending(action);
    try {
      await onAct(action);
    } finally {
      setPending(null);
    }
  };

  const suspendFirst = hide === null;
  const trail = auditTrail(report);

  return (
    <article
      aria-label={`Report: ${report.subject_id}`}
      data-testid="report-detail"
      // from 744 the section titles and rows meet the pane's content edge,
      // as the Settings panes do; from 880 the actions stay at the pane foot
      className="w-full max-w-[720px] px-4 pb-24 pt-[19px] md:px-0 md:pb-10 md:pt-0"
    >
      <SectionTitle>{detailHeading(report)}</SectionTitle>
      <Subject report={report} />

      <SectionTitle>Reporter Context</SectionTitle>
      <div className="mt-2">
        <ContextRow title="Reason" body={reasonLine(report)} />
        <ContextRow title="Reported by" body={reporterLine(report)} />
        <ContextRow title={authorLabel(report)} body={authorLine(report)} />
      </div>

      {open ? (
        <div
          data-testid="report-actions"
          className="grid grid-cols-2 items-center gap-3 px-0 pb-[7px] pt-[7px] min-[560px]:grid-cols-3 md:px-4 min-[880px]:sticky min-[880px]:bottom-0 min-[880px]:z-10 min-[880px]:border-t min-[880px]:border-border min-[880px]:bg-bg min-[880px]:py-3"
        >
          {hide && hideAction ? (
            <DialogAction
              kind="danger"
              loading={pending === hideAction}
              disabled={pending !== null}
              onClick={() => void run(hideAction)}
            >
              {hide}
            </DialogAction>
          ) : null}
          <DialogAction
            kind={suspendFirst ? "danger" : "secondary"}
            loading={pending === "suspend_account"}
            disabled={pending !== null}
            onClick={() => void run("suspend_account")}
          >
            Suspend Account
          </DialogAction>
          <button
            type="button"
            disabled={pending !== null}
            onClick={() => void run("dismiss")}
            className={clsx(
              "col-span-2 h-11 cursor-pointer rounded-card px-6 text-body font-semibold text-accent-text min-[560px]:col-span-1",
              "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
              "disabled:cursor-not-allowed disabled:opacity-40",
            )}
          >
            Dismiss
          </button>
        </div>
      ) : report.action ? (
        <p
          role="status"
          data-testid="report-aftermath"
          className="-mt-2 mb-2 flex min-h-[74px] items-center gap-3 border-b border-border px-4 text-body font-semibold text-text"
        >
          <Check
            size={24}
            strokeWidth={1.5}
            aria-hidden
            className="shrink-0 text-success"
          />
          {aftermath(report.action, report)}
        </p>
      ) : null}

      <SectionTitle>Audit Trail</SectionTitle>
      <ol data-testid="audit-trail" className="mt-2">
        {trail.map((entry) => (
          <li
            key={entry.title}
            className="flex min-h-[68px] items-center gap-3.5 px-4"
          >
            <User
              size={24}
              strokeWidth={1.5}
              aria-hidden
              className="shrink-0 text-text"
            />
            <div className="flex flex-col gap-[3px]">
              <p className="text-body text-text">{entry.title}</p>
              <p className="text-micro text-text-2">{entry.stamp}</p>
            </div>
          </li>
        ))}
      </ol>
    </article>
  );
}
