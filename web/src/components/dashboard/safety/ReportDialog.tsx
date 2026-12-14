"use client";

// Report Sheet as a centred web dialog (Figma Web 12): the reasons, Submit
// Report, then Sent, with Loading while it sends and Error with Try Again.
// When an account stands behind the subject, Sent offers "Block {name}",
// which opens the Block Confirm.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Check } from "@/components/icons";
import { useState } from "react";
import { useReport } from "@/controllers/use-moderation";
import type { ReportSubjectKind } from "@/models";
import { Button } from "@/components/ui/Button";
import { BlockDialog, type BlockTarget } from "./BlockDialog";
import { ChoiceList, ChoiceListSkeleton } from "./ChoiceList";
import { choicesFor, subjectCopy } from "./report-reasons";
import { slowDownMessage } from "@/lib/slow-down";
import { useT } from "@/i18n/I18nProvider";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { Sheet } from "@/components/ui/Sheet";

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
  const [slowDown, setSlowDown] = useState<string | null>(null);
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
    setSlowDown(null);
  };

  const change = (next: boolean) => {
    if (!next) reset();
    onOpenChange(next);
  };

  const submit = async () => {
    const choice = choices.find((c) => c.key === choiceKey);
    if (!choice || phase === "sending") return;
    setPhase("sending");
    setSlowDown(null);
    try {
      await fileReport(subject.kind, subject.id, choice.reason, choice.detail);
      setPhase("sent");
    } catch (e) {
      setSlowDown(slowDownMessage(e, "reports"));
      setPhase("failed");
    }
  };

  const sending = phase === "sending";
  const failed = phase === "failed";

  return (
    <>
      <Sheet
        centered
        bare
        open={open && !blocking}
        onOpenChange={change}
        title={title}
        size="report"
        testId="report-dialog"
      >
        {phase === "sent" ? (
          <div
            data-testid="report-sent"
            className="flex flex-col items-center px-page pb-2 pt-9"
          >
            <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-pressed">
              <Check size={24} aria-hidden />
            </span>
            <h3 className="pt-2.5 font-display text-body-lg font-semibold leading-6 text-text">
              {t("Report sent")}
            </h3>
            <p className="max-w-[290px] pb-11 pt-3 text-center text-body leading-[21px] text-text-2">
              {t("Thanks for helping keep Apparule safe. We will review this")}{" "}
              {noun} {t("and let you know what we decide.")}
            </p>
            <ButtonGroup fill>
              <Button kind="primary" onClick={() => change(false)}>
                {t("Done")}
              </Button>
              {blockTarget ? (
                <Button kind="secondary" onClick={() => setBlocking(true)}>
                  {t("Block")} {blockTarget.name}
                </Button>
              ) : null}
            </ButtonGroup>
          </div>
        ) : (
          <form
            className="px-page pb-2"
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            <p className="pb-4 pt-2 text-body text-text-2">
              {t("Why are you reporting this")} {noun}
              {t("? Your report is private.")}
            </p>
            {failed ? (
              <NoticeRow
                bare
                icon="alert"
                tone="error"
                role="alert"
                title={t("Couldn’t send your report")}
                line={slowDown ?? t("Check your connection and try again.")}
                className="mb-3.5"
              />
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
            <Button
              kind="primary"
              type="submit"
              className="mt-3.5 w-full"
              disabled={choiceKey === null || sending}
            >
              {failed ? t("Try Again") : t("Submit Report")}
            </Button>
          </form>
        )}
      </Sheet>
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
