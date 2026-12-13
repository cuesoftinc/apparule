"use client";

// Staff queue of press and buyer verification requests (R122): the applicant's
// outlet or company, the proof they gave, and Approve or Reject with a note.
// Staff only.
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Shield } from "@/components/icons";
import { useVerificationQueue } from "@/controllers/use-verifications";
import { ApiError } from "@/lib/api";
import { formatAgoPhrase } from "@/lib/format";
import type {
  VerificationDecision,
  VerificationKind,
  VerificationQueueItem,
  VerificationQueueState,
} from "@/models/entities/trade";
import { Button } from "@/components/ui/Button";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Chip } from "@/components/ui/Chip";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "@/components/ui/Skeleton";
import { joinPlace } from "@/lib/format";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "@/components/dashboard/safety/StatePanel";
import { useToasts } from "@/components/dashboard/toast-context";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const KINDS: { key: VerificationKind; label: string }[] = [
  { key: "press", label: N_("Press") },
  { key: "buyer", label: N_("Buyers") },
];

const STATES: { key: VerificationQueueState; label: string }[] = [
  { key: "pending", label: N_("Pending") },
  { key: "verified", label: N_("Verified") },
  { key: "rejected", label: N_("Rejected") },
  { key: "unverified", label: N_("Not Verified") },
];

const STORE_TYPE: Record<string, string> = {
  retail_buyer: N_("Retail Buyer"),
  boutique: N_("Boutique"),
};

/** Only a web address is made a link; anything else is shown as text. */
const webAddress = (value: string) => /^https?:\/\/[^\s/]+/i.test(value);

function RejectSheet({
  item,
  onClose,
  onReject,
}: {
  item: VerificationQueueItem | null;
  onClose: () => void;
  onReject: (item: VerificationQueueItem, note: string) => Promise<void>;
}) {
  const t = useT();
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const missing = note.trim() === "";
  return (
    <Sheet
      open={item !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Reject Request")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!item || missing || busy) return;
          setBusy(true);
          onReject(item, note.trim()).finally(() => setBusy(false));
        }}
      >
        <p className="text-body text-text-2">
          {t("{name} is told why. Say what is missing or unclear.", {
            name: item?.name ?? "",
          })}
        </p>
        <Input
          kind="textarea"
          aria-label={t("Reason")}
          placeholder={t("Say why")}
          maxLength={500}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
        <footer className="flex gap-2">
          <Button kind="secondary" className="flex-1" onClick={onClose}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            className="flex-1"
            disabled={missing}
            loading={busy}
          >
            {t("Reject")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function Line({ children }: { children: string }) {
  return (
    <span className="break-words text-caption text-text-2">{children}</span>
  );
}

function QueueRow({
  item,
  busy,
  onApprove,
  onReject,
}: {
  item: VerificationQueueItem;
  busy: boolean;
  onApprove: () => void;
  onReject: () => void;
}) {
  const t = useT();
  const { detail, verification } = item;
  const place = joinPlace([detail.city, detail.country]);
  const evidence = verification.evidence_url ?? "";
  return (
    <li
      data-testid="verification-row"
      className="flex flex-col gap-2 border-b border-border py-4 last:border-b-0 md:flex-row md:items-start md:gap-4"
    >
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="min-w-0 truncate text-body font-semibold text-text">
          {item.name}
        </span>
        <span className="truncate text-caption text-text-2">
          {verification.requested_at
            ? t("{person} · @{username} · requested {ago}", {
                person: item.person.display_name,
                username: item.person.username,
                ago: formatAgoPhrase(verification.requested_at),
              })
            : t("{person} · @{username}", {
                person: item.person.display_name,
                username: item.person.username,
              })}
        </span>
        {item.kind === "buyer" && detail.role ? (
          <Line>{t(STORE_TYPE[detail.role] ?? detail.role)}</Line>
        ) : null}
        {item.kind === "press" && detail.role ? (
          <Line>{t("Role: {role}", { role: detail.role })}</Line>
        ) : null}
        {place ? <Line>{place}</Line> : null}
        {detail.url ? (
          webAddress(detail.url) ? (
            <a
              href={detail.url}
              target="_blank"
              rel="noreferrer"
              data-testid="verification-site"
              className="w-fit max-w-full cursor-pointer break-all text-caption font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
            >
              {detail.url}
            </a>
          ) : (
            <Line>{detail.url}</Line>
          )
        ) : null}
        {detail.about ? (
          <p className="whitespace-pre-line break-words text-body text-text">
            {detail.about}
          </p>
        ) : null}
        {evidence ? (
          webAddress(evidence) ? (
            <a
              href={evidence}
              target="_blank"
              rel="noreferrer"
              data-testid="verification-evidence"
              className="w-fit max-w-full cursor-pointer break-all text-caption font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
            >
              {t("Proof: {link}", { link: evidence })}
            </a>
          ) : (
            <Line>{t("Proof: {link}", { link: evidence })}</Line>
          )
        ) : null}
        {verification.evidence_note ? (
          <p
            data-testid="verification-note"
            className="whitespace-pre-line break-words text-body text-text"
          >
            {t("Note from the applicant: {note}", {
              note: verification.evidence_note,
            })}
          </p>
        ) : null}
        {verification.decision_note ? (
          <Line>
            {t("Told the applicant: {note}", {
              note: verification.decision_note,
            })}
          </Line>
        ) : null}
      </div>
      {verification.status === "pending" ? (
        <div className="flex flex-wrap gap-2 md:shrink-0 md:justify-end">
          <Button size="sm" loading={busy} onClick={onApprove}>
            {t("Approve")}
          </Button>
          <Button kind="secondary" size="sm" disabled={busy} onClick={onReject}>
            {t("Reject")}
          </Button>
        </div>
      ) : null}
    </li>
  );
}

function QueueSkeleton() {
  const t = useT();
  return (
    <div role="status" aria-busy="true" aria-label={t("Loading")}>
      {[0, 1, 2].map((i) => (
        <div
          key={i}
          className="flex flex-col gap-2 border-b border-border py-4 md:flex-row md:items-start md:gap-4"
        >
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-48 rounded-pill" />
            <Bone className="h-3 w-72 rounded-pill" />
            <Bone className="h-4 w-full max-w-md rounded-pill" />
          </div>
          <Bone className="h-9 w-40 rounded-card" />
        </div>
      ))}
    </div>
  );
}

export function VerificationsView() {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const [kind, setKind] = useState<VerificationKind>("press");
  const [state, setState] = useState<VerificationQueueState>("pending");
  const queue = useVerificationQueue(kind, state);
  const [busyUser, setBusyUser] = useState<string | null>(null);
  const [rejecting, setRejecting] = useState<VerificationQueueItem | null>(
    null,
  );

  const decide = async (
    item: VerificationQueueItem,
    decision: VerificationDecision,
    note: string,
  ) => {
    setBusyUser(item.person.username);
    try {
      await queue.decide(item, decision, note);
      setRejecting(null);
      showToast({
        kind: "success",
        message:
          decision === "approve"
            ? tNow("Verified. The applicant is told.")
            : tNow("Rejected. The applicant is told."),
      });
    } catch (failure) {
      setRejecting(null);
      const settled =
        failure instanceof ApiError &&
        failure.code === "verification_not_pending";
      showToast({
        kind: "error",
        message: settled
          ? N_("Someone already decided this request.")
          : N_("Couldn’t save the decision — try again."),
      });
      queue.reload();
    } finally {
      setBusyUser(null);
    }
  };

  const panel = queue.forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title={t("Verifications are for Apparule staff")}
      body={t(
        "Sign in with a staff account to review press and buyer accounts.",
      )}
    />
  ) : queue.error ? (
    <StatePanel
      kind="error"
      title={t("Couldn’t load the verifications")}
      body={t("Check your connection and try again.")}
      actionLabel={t("Try Again")}
      onAction={() => queue.reload()}
    />
  ) : null;

  return (
    <AppPage>
      <PageHeader
        title={t("Verifications")}
        back={{
          label: N_("Back"),
          onBack: () => router.push("/dashboard/admin/moderation"),
        }}
      />
      {panel && !queue.loading ? (
        <PageState>{panel}</PageState>
      ) : (
        <>
          <PageToolbar label={t("Verification lists")}>
            <div className="flex flex-col gap-2 px-4 pt-3 md:px-0 md:pt-0">
              <div
                role="group"
                aria-label={t("Account kind")}
                className="flex flex-wrap gap-2"
              >
                {KINDS.map((item) => (
                  <Chip
                    key={item.key}
                    kind={kind === item.key ? "selected" : "default"}
                    label={t(item.label)}
                    aria-pressed={kind === item.key}
                    onClick={() => setKind(item.key)}
                  />
                ))}
              </div>
              <div
                role="group"
                aria-label={t("Request state")}
                className="flex flex-wrap gap-2"
              >
                {STATES.map((item) => (
                  <Chip
                    key={item.key}
                    kind={state === item.key ? "selected" : "default"}
                    label={t(item.label)}
                    aria-pressed={state === item.key}
                    onClick={() => setState(item.key)}
                  />
                ))}
              </div>
            </div>
          </PageToolbar>
          <PageBody>
            {queue.loading ? (
              <QueueSkeleton />
            ) : queue.items.length === 0 ? (
              <p
                role="status"
                data-state="empty"
                className="px-4 py-4 text-body text-text-2 md:px-0"
              >
                {t("No requests in this list.")}
              </p>
            ) : (
              <ul
                aria-label={t("Verification Requests")}
                className="px-4 md:px-0"
              >
                {queue.items.map((item) => (
                  <QueueRow
                    key={`${item.kind}:${item.person.username}`}
                    item={item}
                    busy={busyUser === item.person.username}
                    onApprove={() => void decide(item, "approve", "")}
                    onReject={() => setRejecting(item)}
                  />
                ))}
              </ul>
            )}
            <PagedFooter
              hasMore={queue.hasMore && !queue.loading}
              loading={queue.loadingMore}
              failed={queue.moreFailed}
              onLoadMore={() => void queue.more()}
              count={queue.items.length}
              skeleton={<QueueSkeleton />}
              testId="verifications-footer"
            />
          </PageBody>
        </>
      )}
      <RejectSheet
        key={
          rejecting ? `${rejecting.kind}:${rejecting.person.username}` : "none"
        }
        item={rejecting}
        onClose={() => setRejecting(null)}
        onReject={(item, note) => decide(item, "reject", note)}
      />
    </AppPage>
  );
}
