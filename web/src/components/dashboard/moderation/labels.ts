// Wording of the staff queue (Figma Web 12): row lines, the reporter
// context, the audit trail and what each action says it did.
import { formatAgo, formatAgoPhrase, formatStampUtc } from "@/lib/format";
import type { ModerationAction, Report, ReportReason } from "@/models";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

const REASON: Record<ReportReason, string> = {
  spam: N_("Spam"),
  inappropriate: N_("Inappropriate content"),
  counterfeit: N_("Counterfeit"),
  harassment: N_("Harassment"),
  other: N_("Other"),
  intellectual_property: N_("Copied design"),
  scam: N_("Scam"),
  minor_safety: N_("Child Safety"),
  impersonation: N_("Impersonation"),
  misleading_ad: N_("Misleading ad"),
  blocked: N_("Blocked"),
};

/** "Misleading price" from a detail of "Misleading price: …", else the reason's name. */
export function reasonLabel(report: Report): string {
  const lead = report.detail?.split(":")[0]?.trim();
  if (report.detail?.includes(":") && lead) return lead;
  return REASON[report.reason];
}

export function rowTitle(report: Report): string {
  const preview = report.subject_preview;
  switch (report.subject_kind) {
    case "post":
    case "reel":
      return tNow("Look by {name}", {
        name: preview.author_username ?? tNow("a designer"),
      });
    case "account":
      return tNow("Account @{subjectId}", {
        subjectId: preview.author_username ?? report.subject_id,
      });
    case "comment":
      return tNow("Comment on {title}", {
        title: preview.subject_title ?? tNow("a post"),
      });
    case "story":
      return tNow("Story by {name}", {
        name: preview.author_username ?? tNow("a designer"),
      });
    case "message":
      return tNow("Message from {name}", {
        name: preview.author_username ?? tNow("a member"),
      });
    case "conversation":
      return report.preview?.conversation_kind === "group"
        ? tNow("Reported group")
        : tNow("Reported conversation");
    default:
      return tNow("Reported {subjectKind}", {
        subjectKind: report.subject_kind,
      });
  }
}

/** A live stream chat comment's report: subject live, id live_comment:{id}. */
export const isLiveComment = (report: Report) =>
  report.subject_kind === "live" &&
  report.subject_id.startsWith("live_comment:");

const isComment = (report: Report) =>
  report.subject_kind === "comment" || isLiveComment(report);

const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? "" : "s"}`;

const ACTION_PAST: Record<ModerationAction, (r: Report) => string> = {
  hide_post: (r) =>
    isComment(r) ? tNow("Comment hidden") : tNow("Post hidden"),
  hide_story: () => tNow("Story hidden"),
  hide_event: () => tNow("Event hidden"),
  hide_review: () => tNow("Review hidden"),
  cut_live: () => tNow("Live stream ended"),
  pause_ad: () => tNow("Ad paused"),
  restrict_messaging: (r) =>
    tNow("Messaging restricted for {days} days", { days: r.action_days ?? 7 }),
  suspend_account: () => tNow("Account suspended"),
  remove_message: (r) =>
    r.subject_kind === "message"
      ? tNow("Message removed")
      : tNow("Messages removed"),
  remove_member: () => tNow("Removed from the group"),
  dismiss: () => tNow("Report dismissed"),
  approve_upload: () => tNow("Upload approved"),
};

export const actionPast = (action: ModerationAction, report: Report) =>
  ACTION_PAST[action](report);

const ACTION_SHORT: Record<ModerationAction, string> = {
  hide_post: N_("Hidden"),
  hide_story: N_("Hidden"),
  hide_event: N_("Hidden"),
  hide_review: N_("Hidden"),
  cut_live: N_("Ended"),
  pause_ad: N_("Paused"),
  restrict_messaging: N_("Restricted"),
  suspend_account: N_("Suspended"),
  remove_message: N_("Removed"),
  remove_member: N_("Removed"),
  dismiss: N_("Dismissed"),
  approve_upload: N_("Approved"),
};

/** "Misleading price · 3 reports · 2h", or what was done once answered. */
export function rowMeta(report: Report, now: Date = new Date()): string {
  if (report.status === "open") {
    return [
      reasonLabel(report),
      plural(report.report_count ?? 1, "report"),
      formatAgo(report.created_at, now),
    ].join(" · ");
  }
  const done = report.action ? ACTION_SHORT[report.action] : tNow("Answered");
  return [
    reasonLabel(report),
    done,
    formatAgo(report.actioned_at ?? report.created_at, now),
  ].join(" · ");
}

export function detailHeading(report: Report): string {
  switch (report.subject_kind) {
    case "post":
    case "reel":
      return tNow("Reported Look");
    case "account":
      return tNow("Reported Account");
    case "comment":
      return tNow("Reported Comment");
    case "story":
      return tNow("Reported Story");
    case "message":
      return tNow("Reported Message");
    case "conversation":
      return report.preview?.conversation_kind === "group"
        ? tNow("Reported Group")
        : tNow("Reported Conversation");
    default:
      return tNow("Reported Item");
  }
}

export function authorLabel(report: Report): string {
  switch (report.subject_kind) {
    case "post":
    case "reel":
    case "story":
      return tNow("Designer");
    case "comment":
      return tNow("Commenter");
    case "message":
      return tNow("Sender");
    default:
      return tNow("Account");
  }
}

export function reasonLine(report: Report): string {
  return report.detail ?? REASON[report.reason];
}

export function reporterLine(report: Report, now: Date = new Date()): string {
  const others = (report.report_count ?? 1) - 1;
  const who =
    others > 0
      ? tNow(
          others === 1 ? "{name} and 1 other" : "{name} and {count} others",
          { name: report.reporter.username, count: others },
        )
      : report.reporter.username;
  return tNow("{who} · first report {agoPhrase}", {
    who: who,
    agoPhrase: formatAgoPhrase(report.created_at, now),
  });
}

export function authorLine(report: Report): string {
  const p = report.subject_preview;
  const prior = p.author_prior_actions ?? 0;
  return [
    p.author_username ?? "unknown",
    p.author_city,
    prior === 0 ? "no earlier actions" : `${plural(prior, "earlier action")}`,
  ]
    .filter(Boolean)
    .join(" · ");
}

const AFTERMATH: Record<ModerationAction, (r: Report) => string> = {
  hide_post: (r) =>
    isComment(r)
      ? tNow(
          "Comment hidden. The author was told why and can ask for a review.",
        )
      : tNow(
          "Post hidden. The designer was told why and can ask for a review.",
        ),
  hide_story: () =>
    tNow("Story hidden. The designer was told why and can ask for a review."),
  hide_event: () => tNow("Event hidden."),
  hide_review: () => tNow("Review hidden."),
  cut_live: () => tNow("Live stream ended."),
  pause_ad: () => tNow("Ad paused."),
  restrict_messaging: (r) =>
    tNow(
      "Messaging restricted for {days} days. They can't start conversations or message people who don't follow them.",
      { days: r.action_days ?? 7 },
    ),
  suspend_account: () =>
    tNow(
      "Account suspended. The account holder was told why and can ask for a review.",
    ),
  remove_message: (r) =>
    r.subject_kind === "message"
      ? tNow(
          "Message removed for everyone in the chat. Staff keep the held copy until its hold ends.",
        )
      : tNow(
          "Messages removed for everyone in the chat. Staff keep the held copy until its hold ends.",
        ),
  remove_member: () =>
    tNow("Removed from the group. The group reads that Apparule removed them."),
  dismiss: () => tNow("Report dismissed. The reporters were not told."),
  approve_upload: () => tNow("Upload approved."),
};

export const aftermath = (action: ModerationAction, report: Report) =>
  AFTERMATH[action](report);

export interface AuditEntry {
  title: string;
  stamp: string;
}

/** Report opened, then what moderation did and who did it. */
export function auditTrail(report: Report): AuditEntry[] {
  const entries: AuditEntry[] = [
    { title: N_("Report opened"), stamp: formatStampUtc(report.created_at) },
  ];
  if (report.action && report.actioned_at) {
    entries.push({
      title: tNow("{action} by {name}", {
        action: actionPast(report.action, report),
        name: report.actioned_by?.username ?? tNow("staff"),
      }),
      stamp: formatStampUtc(report.actioned_at),
    });
  }
  return entries;
}
