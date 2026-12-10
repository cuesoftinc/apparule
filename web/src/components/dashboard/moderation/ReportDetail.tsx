"use client";

// The open report (Figma Web 12): the reported look, the reporter context,
// Hide, Suspend and Dismiss, then the audit trail. Once answered the buttons
// give way to what was done. A message or conversation report shows its held
// lines and the chat actions (ruling C115): remove the message or the picked
// lines, restrict or suspend the sender or the picked member, and in a group
// remove them.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check, User } from "lucide-react";
import Image from "next/image";
import { useState, type ReactNode } from "react";
import { formatMoney } from "@/lib/format";
import type { ModerationAction, ModerationActionInput, Report } from "@/models";
import { Bone } from "../settings/PaneParts";
import { DialogAction } from "../vault/DialogAction";
import { HeldMessages, MemberPicker, heldSenders } from "./HeldMessages";
import {
  aftermath,
  auditTrail,
  authorLabel,
  authorLine,
  detailHeading,
  isLiveComment,
  reasonLine,
  reporterLine,
} from "./labels";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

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
  const t = useT();
  const p = report.subject_preview;
  const name = p.author_display_name ?? p.author_username ?? tNow("Unknown");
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

                  {t("Fits You")}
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
      return { hide: N_("Hide Post"), hideAction: "hide_post" };
    case "comment":
      return { hide: N_("Hide Comment"), hideAction: "hide_post" };
    case "story":
      return { hide: N_("Hide Story"), hideAction: "hide_story" };
    case "event":
      return { hide: N_("Hide Event"), hideAction: "hide_event" };
    case "review":
      return { hide: N_("Hide Review"), hideAction: "hide_review" };
    case "live":
      return isLiveComment(report)
        ? { hide: N_("Hide Comment"), hideAction: "hide_post" }
        : { hide: N_("End Live Stream"), hideAction: "cut_live" };
    case "ad":
      return { hide: N_("Pause Ad"), hideAction: "pause_ad" };
    default:
      return { hide: null, hideAction: null };
  }
}

interface ChatAction {
  key: string;
  label: string;
  action: ModerationAction;
  input?: ModerationActionInput;
  kind: "danger" | "secondary";
  disabled: boolean;
}

/** The chat actions a message or conversation report offers, in order. */
function chatActionsFor(
  report: Report,
  picked: ReadonlySet<string>,
  member: string | null,
): ChatAction[] | null {
  if (report.subject_kind === "message") {
    return [
      {
        key: "remove",
        label: N_("Remove Message"),
        action: "remove_message",
        kind: "danger",
        disabled: false,
      },
      {
        key: "restrict-7",
        label: N_("Restrict for 7 Days"),
        action: "restrict_messaging",
        input: { days: 7 },
        kind: "secondary",
        disabled: false,
      },
      {
        key: "restrict-30",
        label: N_("Restrict for 30 Days"),
        action: "restrict_messaging",
        input: { days: 30 },
        kind: "secondary",
        disabled: false,
      },
      {
        key: "suspend",
        label: N_("Suspend Account"),
        action: "suspend_account",
        kind: "secondary",
        disabled: false,
      },
    ];
  }
  if (report.subject_kind !== "conversation") return null;
  const account = member ?? undefined;
  const actions: ChatAction[] = [
    {
      key: "remove",
      label: N_("Remove Messages"),
      action: "remove_message",
      input: { message_ids: [...picked] },
      kind: "danger",
      disabled: picked.size === 0,
    },
    {
      key: "restrict-7",
      label: N_("Restrict for 7 Days"),
      action: "restrict_messaging",
      input: { days: 7, account },
      kind: "secondary",
      disabled: member === null,
    },
    {
      key: "restrict-30",
      label: N_("Restrict for 30 Days"),
      action: "restrict_messaging",
      input: { days: 30, account },
      kind: "secondary",
      disabled: member === null,
    },
    {
      key: "suspend",
      label: N_("Suspend Account"),
      action: "suspend_account",
      input: { account },
      kind: "secondary",
      disabled: member === null,
    },
  ];
  if (report.preview?.conversation_kind === "group") {
    actions.push({
      key: "remove-member",
      label: N_("Remove from Group"),
      action: "remove_member",
      input: { account },
      kind: "secondary",
      disabled: member === null,
    });
  }
  return actions;
}

/**
 * The report's actions from 880: the pane's footer, after the audit trail,
 * at the pane foot and in view as the report scrolls; its rule runs from
 * one content edge of the pane to the other.
 */
const REPORT_ACTIONS =
  "min-[880px]:sticky min-[880px]:bottom-0 min-[880px]:z-10 min-[880px]:order-last min-[880px]:mx-4 min-[880px]:mt-auto min-[880px]:border-t min-[880px]:border-border min-[880px]:bg-bg min-[880px]:px-0 min-[880px]:py-3";
export function ReportDetail({
  report,
  onAct,
}: {
  report: Report;
  onAct: (
    action: ModerationAction,
    input?: ModerationActionInput,
  ) => Promise<unknown>;
}) {
  const t = useT();
  const [pending, setPending] = useState<string | null>(null);
  const [picked, setPicked] = useState<ReadonlySet<string>>(new Set());
  const [member, setMember] = useState<string | null>(null);
  const { hide, hideAction } = actionsFor(report);
  const open = report.status === "open";
  const held = report.preview?.messages ?? [];
  const conversation = report.subject_kind === "conversation";
  const chatActions = chatActionsFor(report, picked, member);
  const members = conversation ? heldSenders(held) : [];

  const run = async (
    key: string,
    action: ModerationAction,
    input?: ModerationActionInput,
  ) => {
    if (pending) return;
    setPending(key);
    try {
      await (input ? onAct(action, input) : onAct(action));
    } finally {
      setPending(null);
    }
  };

  const toggle = (id: string) =>
    setPicked((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });

  const suspendFirst = hide === null;
  const trail = auditTrail(report);

  return (
    <article
      aria-label={t("Report: {subjectId}", { subjectId: report.subject_id })}
      data-testid="report-detail"
      // from 744 the section titles and rows meet the pane's content edge,
      // as the Settings panes do; from 880 the article fills the pane and
      // its actions are the pane's footer (REPORT_ACTIONS)
      className="w-full max-w-[720px] px-4 pb-24 pt-[19px] md:px-0 md:pb-10 md:pt-0 min-[880px]:flex min-[880px]:max-w-none min-[880px]:flex-1 min-[880px]:flex-col min-[880px]:pb-0"
    >
      <SectionTitle>{detailHeading(report)}</SectionTitle>
      <Subject report={report} />

      <SectionTitle>{t("Reporter Context")}</SectionTitle>
      <div className="mt-2">
        <ContextRow title={t("Reason")} body={reasonLine(report)} />
        <ContextRow title={t("Reported by")} body={reporterLine(report)} />
        <ContextRow title={authorLabel(report)} body={authorLine(report)} />
      </div>

      {held.length > 0 ? (
        <>
          <SectionTitle>{t("Held Messages")}</SectionTitle>
          <HeldMessages
            lines={held}
            selected={open && conversation ? picked : undefined}
            onToggle={open && conversation ? toggle : undefined}
          />
        </>
      ) : null}
      {open && members.length > 0 ? (
        <>
          <SectionTitle>{t("Member to Act On")}</SectionTitle>
          <MemberPicker members={members} picked={member} onPick={setMember} />
        </>
      ) : null}

      {open && chatActions ? (
        <div
          data-testid="report-actions"
          className={clsx(
            "grid grid-cols-2 items-center gap-3 px-0 pb-[7px] pt-[7px] min-[560px]:grid-cols-3",
            REPORT_ACTIONS,
          )}
        >
          {chatActions.map((a) => (
            <DialogAction
              key={a.key}
              kind={a.kind}
              loading={pending === a.key}
              disabled={pending !== null || a.disabled}
              onClick={() => void run(a.key, a.action, a.input)}
            >
              {a.label}
            </DialogAction>
          ))}
          <Pressable
            type="button"
            disabled={pending !== null}
            onClick={() => void run("dismiss", "dismiss")}
            className={clsx(
              "col-span-2 h-11 cursor-pointer rounded-card px-6 text-body font-semibold text-accent-text min-[560px]:col-span-1",
              "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
              "disabled:cursor-not-allowed disabled:opacity-40",
            )}
          >
            {t("Dismiss")}
          </Pressable>
        </div>
      ) : open ? (
        <div
          data-testid="report-actions"
          className={clsx(
            "grid grid-cols-2 items-center gap-3 px-0 pb-[7px] pt-[7px] min-[560px]:grid-cols-3 md:px-4",
            REPORT_ACTIONS,
          )}
        >
          {hide && hideAction ? (
            <DialogAction
              kind="danger"
              loading={pending === hideAction}
              disabled={pending !== null}
              onClick={() => void run(hideAction, hideAction)}
            >
              {hide}
            </DialogAction>
          ) : null}
          <DialogAction
            kind={suspendFirst ? "danger" : "secondary"}
            loading={pending === "suspend_account"}
            disabled={pending !== null}
            onClick={() => void run("suspend_account", "suspend_account")}
          >
            {t("Suspend Account")}
          </DialogAction>
          <Pressable
            type="button"
            disabled={pending !== null}
            onClick={() => void run("dismiss", "dismiss")}
            className={clsx(
              "col-span-2 h-11 cursor-pointer rounded-card px-6 text-body font-semibold text-accent-text min-[560px]:col-span-1",
              "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
              "disabled:cursor-not-allowed disabled:opacity-40",
            )}
          >
            {t("Dismiss")}
          </Pressable>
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

      <SectionTitle>{t("Audit Trail")}</SectionTitle>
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

/**
 * The open report while the queue loads (from 880, beside the list): the
 * section titles, the subject card and the Reporter Context rows where
 * ReportDetail draws them.
 */
export function ReportSkeleton() {
  const title = (w: string) => (
    <div className="px-4 pb-2.5 pt-5">
      <span className="flex h-5 items-center">
        <Bone className={`h-3.5 rounded-pill ${w}`} />
      </span>
    </div>
  );
  return (
    // the queue's skeleton announces the load; this one only draws it
    <div
      aria-hidden
      data-testid="report-skeleton"
      className="flex w-full flex-col"
    >
      {title("w-28")}
      <Bone className="mx-4 mb-[7px] mt-[15px] h-80 w-[180px] rounded-[20px]" />
      {title("w-36")}
      <div className="mt-2">
        {[0, 1, 2].map((i) => (
          <div key={i} className="flex min-h-[68px] items-center gap-3.5 px-4">
            <Bone className="size-6 shrink-0 rounded-md" />
            <div className="flex min-w-0 flex-col gap-[3px]">
              <span className="flex h-5 items-center">
                <Bone className="h-3 w-24 rounded-pill" />
              </span>
              <span className="flex h-4 items-center">
                <Bone className="h-3 w-48 rounded-pill" />
              </span>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
