// The reasons of the Figma Report Sheet plus Child Safety (ruling C115), and
// the wire reason each one sends (the phone app's safety_sheets.dart): "Not
// fashion" has no wire reason, so it goes as "other" with a note that names
// it; Child Safety sends minor_safety, which tops the staff queue.
import type { ReportReason, ReportSubjectKind } from "@/models";
import { N_ } from "@/i18n/marker";

export interface ReasonChoice {
  key: string;
  label: string;
  reason: ReportReason;
  detail?: string;
}

export const REPORT_CHOICES: ReasonChoice[] = [
  {
    key: "not-fashion",
    label: N_("Not fashion"),
    reason: "other",
    detail: N_("Not fashion"),
  },
  { key: "spam", label: N_("Spam or scam"), reason: "spam" },
  {
    key: "nudity",
    label: N_("Nudity or sexual content"),
    reason: "inappropriate",
  },
  { key: "hate", label: N_("Hate or harassment"), reason: "harassment" },
  {
    key: "copied",
    label: N_("Copied or stolen design"),
    reason: "intellectual_property",
  },
  { key: "child-safety", label: N_("Child Safety"), reason: "minor_safety" },
  { key: "else", label: N_("Something else"), reason: "other" },
];

const MISLEADING_AD: ReasonChoice = {
  key: "misleading-ad",
  label: N_("Misleading ad"),
  reason: "misleading_ad",
};

export function choicesFor(kind: ReportSubjectKind): ReasonChoice[] {
  return kind === "ad" ? [...REPORT_CHOICES, MISLEADING_AD] : REPORT_CHOICES;
}

const SUBJECT: Record<ReportSubjectKind, { title: string; noun: string }> = {
  post: { title: N_("Report Post"), noun: "post" },
  comment: { title: N_("Report Comment"), noun: "comment" },
  reel: { title: N_("Report Reel"), noun: "Reel" },
  story: { title: N_("Report Story"), noun: "story" },
  account: { title: N_("Report Profile"), noun: "profile" },
  message: { title: N_("Report Message"), noun: "message" },
  live: { title: N_("Report Live Stream"), noun: "live stream" },
  event: { title: N_("Report Event"), noun: "event" },
  conversation: { title: N_("Report Conversation"), noun: "conversation" },
  ad: { title: N_("Report Ad"), noun: "ad" },
  review: { title: N_("Report Review"), noun: "review" },
};

export const subjectCopy = (kind: ReportSubjectKind) => SUBJECT[kind];
