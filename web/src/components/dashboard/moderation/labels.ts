// Wording of the staff queue (Figma Web 12): row lines, the reporter
// context, the audit trail and what each action says it did.
import { formatAgo, formatAgoPhrase, formatStampUtc } from "@/lib/format";
import type { ModerationAction, Report, ReportReason } from "@/models";
import { N_ } from "@/i18n/marker";

const REASON: Record<ReportReason, string> = {
  spam: "Spam",
  inappropriate: "Inappropriate content",
  counterfeit: "Counterfeit",
  harassment: "Harassment",
  other: "Other",
  intellectual_property: "Copied design",
  scam: "Scam",
  minor_safety: "Child Safety",
  impersonation: "Impersonation",
  misleading_ad: "Misleading ad",
  blocked: "Blocked",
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
      return `Look by ${preview.author_username ?? "a designer"}`;
    case "account":
      return `Account @${preview.author_username ?? report.subject_id}`;
    case "comment":
      return `Comment on ${preview.subject_title ?? "a post"}`;
    case "story":
      return `Story by ${preview.author_username ?? "a designer"}`;
    case "message":
      return `Message from ${preview.author_username ?? "a member"}`;
    case "conversation":
      return report.preview?.conversation_kind === "group"
        ? "Reported group"
        : "Reported conversation";
    default:
      return `Reported ${report.subject_kind}`;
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
  hide_post: (r) => (isComment(r) ? "Comment hidden" : "Post hidden"),
  hide_story: () => "Story hidden",
  hide_event: () => "Event hidden",
  hide_review: () => "Review hidden",
  cut_live: () => "Live stream ended",
  pause_ad: () => "Ad paused",
  restrict_messaging: (r) =>
    `Messaging restricted for ${r.action_days ?? 7} days`,
  suspend_account: () => "Account suspended",
  remove_message: (r) =>
    r.subject_kind === "message" ? "Message removed" : "Messages removed",
  remove_member: () => "Removed from the group",
  dismiss: () => "Report dismissed",
  approve_upload: () => "Upload approved",
};

export const actionPast = (action: ModerationAction, report: Report) =>
  ACTION_PAST[action](report);

const ACTION_SHORT: Record<ModerationAction, string> = {
  hide_post: "Hidden",
  hide_story: "Hidden",
  hide_event: "Hidden",
  hide_review: "Hidden",
  cut_live: "Ended",
  pause_ad: "Paused",
  restrict_messaging: "Restricted",
  suspend_account: "Suspended",
  remove_message: "Removed",
  remove_member: "Removed",
  dismiss: "Dismissed",
  approve_upload: "Approved",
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
  const done = report.action ? ACTION_SHORT[report.action] : "Answered";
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
      return "Reported Look";
    case "account":
      return "Reported Account";
    case "comment":
      return "Reported Comment";
    case "story":
      return "Reported Story";
    case "message":
      return "Reported Message";
    case "conversation":
      return report.preview?.conversation_kind === "group"
        ? "Reported Group"
        : "Reported Conversation";
    default:
      return "Reported Item";
  }
}

export function authorLabel(report: Report): string {
  switch (report.subject_kind) {
    case "post":
    case "reel":
    case "story":
      return "Designer";
    case "comment":
      return "Commenter";
    case "message":
      return "Sender";
    default:
      return "Account";
  }
}

export function reasonLine(report: Report): string {
  return report.detail ?? REASON[report.reason];
}

export function reporterLine(report: Report, now: Date = new Date()): string {
  const others = (report.report_count ?? 1) - 1;
  const who =
    others > 0
      ? `${report.reporter.username} and ${plural(others, "other")}`
      : report.reporter.username;
  return `${who} · first report ${formatAgoPhrase(report.created_at, now)}`;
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
      ? "Comment hidden. The author was told why and can ask for a review."
      : "Post hidden. The designer was told why and can ask for a review.",
  hide_story: () =>
    "Story hidden. The designer was told why and can ask for a review.",
  hide_event: () => "Event hidden.",
  hide_review: () => "Review hidden.",
  cut_live: () => "Live stream ended.",
  pause_ad: () => "Ad paused.",
  restrict_messaging: (r) =>
    `Messaging restricted for ${r.action_days ?? 7} days. They can't start conversations or message people who don't follow them.`,
  suspend_account: () =>
    "Account suspended. The account holder was told why and can ask for a review.",
  remove_message: (r) =>
    r.subject_kind === "message"
      ? "Message removed for everyone in the chat. Staff keep the held copy until its hold ends."
      : "Messages removed for everyone in the chat. Staff keep the held copy until its hold ends.",
  remove_member: () =>
    "Removed from the group. The group reads that Apparule removed them.",
  dismiss: () => "Report dismissed. The reporters were not told.",
  approve_upload: () => "Upload approved.",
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
      title: `${actionPast(report.action, report)} by ${report.actioned_by?.username ?? "staff"}`,
      stamp: formatStampUtc(report.actioned_at),
    });
  }
  return entries;
}
