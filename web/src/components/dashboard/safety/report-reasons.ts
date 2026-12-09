// The reasons of the Figma Report Sheet plus Child Safety (ruling C115), and
// the wire reason each one sends (the phone app's safety_sheets.dart): "Not
// fashion" has no wire reason, so it goes as "other" with a note that names
// it; Child Safety sends minor_safety, which tops the staff queue.
import type { ReportReason, ReportSubjectKind } from "@/models";

export interface ReasonChoice {
  key: string;
  label: string;
  reason: ReportReason;
  detail?: string;
}

export const REPORT_CHOICES: ReasonChoice[] = [
  {
    key: "not-fashion",
    label: "Not fashion",
    reason: "other",
    detail: "Not fashion",
  },
  { key: "spam", label: "Spam or scam", reason: "spam" },
  {
    key: "nudity",
    label: "Nudity or sexual content",
    reason: "inappropriate",
  },
  { key: "hate", label: "Hate or harassment", reason: "harassment" },
  {
    key: "copied",
    label: "Copied or stolen design",
    reason: "intellectual_property",
  },
  { key: "child-safety", label: "Child Safety", reason: "minor_safety" },
  { key: "else", label: "Something else", reason: "other" },
];

const MISLEADING_AD: ReasonChoice = {
  key: "misleading-ad",
  label: "Misleading ad",
  reason: "misleading_ad",
};

export function choicesFor(kind: ReportSubjectKind): ReasonChoice[] {
  return kind === "ad" ? [...REPORT_CHOICES, MISLEADING_AD] : REPORT_CHOICES;
}

const SUBJECT: Record<ReportSubjectKind, { title: string; noun: string }> = {
  post: { title: "Report Post", noun: "post" },
  comment: { title: "Report Comment", noun: "comment" },
  reel: { title: "Report Reel", noun: "Reel" },
  story: { title: "Report Story", noun: "story" },
  account: { title: "Report Profile", noun: "profile" },
  message: { title: "Report Message", noun: "message" },
  live: { title: "Report Live Stream", noun: "live stream" },
  event: { title: "Report Event", noun: "event" },
  conversation: { title: "Report Conversation", noun: "conversation" },
  ad: { title: "Report Ad", noun: "ad" },
  review: { title: "Report Review", noun: "review" },
};

export const subjectCopy = (kind: ReportSubjectKind) => SUBJECT[kind];
