"use client";

// Report Sheet as a centred web dialog (Figma Web 12): the reasons, Submit
// Report, then Sent, with Loading while it sends and Error with Try Again.
// When an account stands behind the subject, Sent offers "Block {name}",
// which opens the Block Confirm.
import { Check } from "lucide-react";
import { useState } from "react";
import { useReport } from "@/controllers/use-moderation";
import type { ReportSubjectKind } from "@/models";
import { DialogAction } from "../vault/DialogAction";
import { VaultDialog } from "../vault/VaultDialog";
import { BannerRow } from "./BannerRow";
import { BlockDialog, type BlockTarget } from "./BlockDialog";
import { ChoiceList, ChoiceListSkeleton } from "./ChoiceList";
import { choicesFor, subjectCopy } from "./report-reasons";
import { useT } from "@/i18n/I18nProvider";

export interface ReportDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  subject: { kind: ReportSubjectKind; id: string };
  /** The account behind the subject; adds "Block {name}" once the report is sent. */
  blockTarget?: BlockTarget | null;
  /**
   * Called once Block from the Sent state blocked the account, exactly as a
   * direct Block's: a page that is the blocked person's leaves.
   */
  onBlocked?: (target: BlockTarget) => void;
}

type Phase = "choosing" | "sending" | "failed" | "sent";

export function ReportDialog({
  open,
  onOpenChange,
  subject,
  blockTarget,
  onBlocked,
}: ReportDialogProps) {
  const t = useT();
  const { fileReport } = useReport();
  const [choiceKey, setChoiceKey] = useState<string | null>(null);
  const [phase, setPhase] = useState<Phase>("choosing");
  const [blocking, setBlocking] = useState(false);
  const choices = choicesFor(subject.kind);
  // A live chat line goes out as subject live with a live_comment: id.
  const { title, noun } = subjectCopy(
    subject.kind === "live" && subject.id.startsWith("live_comment:")
      ? "comment"
      : subject.kind,
  );

  const reset = () => {
    setChoiceKey(null);
    setPhase("choosing");
    setBlocking(false);
  };

  const change = (next: boolean) => {
    if (!next) reset();
    onOpenChange(next);
  };

  const submit = async () => {
    const choice = choices.find((c) => c.key === choiceKey);
    if (!choice || phase === "sending") return;
    setPhase("sending");
    try {
      await fileReport(subject.kind, subject.id, choice.reason, choice.detail);
      setPhase("sent");
    } catch {
      setPhase("failed");
    }
  };

  const sending = phase === "sending";
  const failed = phase === "failed";

  return (
    <>
      <VaultDialog
        open={open && !blocking}
        onOpenChange={change}
        title={title}
        size="report"
        testId="report-dialog"
      >
        {phase === "sent" ? (
          <div
            data-testid="report-sent"
            className="flex flex-col items-center px-4 pb-2 pt-9"
          >
            <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-pressed">
              <Check size={24} aria-hidden />
            </span>
            <h3 className="pt-2.5 font-display text-[18px] font-semibold leading-6 text-text">
              {t("Report sent")}
            </h3>
            <p className="max-w-[290px] pb-[45px] pt-3 text-center text-body leading-[21px] text-text-2">
              {t("Thanks for helping keep Apparule safe. We will review this")}{" "}
              {noun} {t("and let you know what we decide.")}
            </p>
            <DialogAction
              size="xl"
              className="w-full"
              onClick={() => change(false)}
            >
              {t("Done")}
            </DialogAction>
            {blockTarget ? (
              <DialogAction
                kind="secondary"
                size="xl"
                className="mt-3.5 w-full"
                onClick={() => setBlocking(true)}
              >
                {t("Block")} {blockTarget.name}
              </DialogAction>
            ) : null}
          </div>
        ) : (
          <form
            className="px-4 pb-2"
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            <p className="pb-[15px] pt-[7px] text-body text-text-2">
              {t("Why are you reporting this")} {noun}
              {t("? Your report is private.")}
            </p>
            {failed ? (
              <BannerRow
                tone="error"
                title={t("Couldn’t send your report")}
                className="mb-3.5"
              >
                {t("Check your connection and try again.")}
              </BannerRow>
            ) : null}
            {sending ? (
              <ChoiceListSkeleton rows={choices.length} />
            ) : (
              <ChoiceList
                label={t("Reason")}
                choices={choices}
                value={choiceKey}
                onChange={setChoiceKey}
              />
            )}
            <DialogAction
              type="submit"
              size="xl"
              className="mt-3.5 w-full"
              disabled={choiceKey === null || sending}
            >
              {failed ? t("Try Again") : t("Submit Report")}
            </DialogAction>
          </form>
        )}
      </VaultDialog>
      {blockTarget ? (
        <BlockDialog
          open={open && blocking}
          onOpenChange={change}
          target={blockTarget}
          from={subject}
          onBlocked={onBlocked}
        />
      ) : null}
    </>
  );
}
