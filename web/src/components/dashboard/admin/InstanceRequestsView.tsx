"use client";

// Staff queue of cloud instance requests (APP-002, #358): who asked, what they
// wrote, where each stands, and the moves staff may make. Staff provision the
// instance by hand (deploy-runbook.md), then record the address here; the
// requester is notified on every change. Staff only.
import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { Shield } from "@/components/icons";
import { useInstanceQueue } from "@/controllers/use-instance-queue";
import {
  INSTANCE_MOVES,
  OPEN_INSTANCE_STATUSES,
  type InstanceRequestStatus,
  type InstanceStatusInput,
  type StaffInstanceRequest,
} from "@/models";
import { Button } from "@/components/ui/Button";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Chip } from "@/components/ui/Chip";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "@/components/ui/Skeleton";
import { formatAgoPhrase } from "@/lib/format";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "@/components/dashboard/safety/StatePanel";
import { useToasts } from "@/components/dashboard/toast-context";
import { InstanceStatusPill } from "@/components/dashboard/cloud/InstanceStatusPill";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

type Move = Exclude<InstanceRequestStatus, "queued">;
type Filter = "open" | "active" | "closed" | "all";

const FILTERS: { key: Filter; label: string }[] = [
  { key: "open", label: N_("Open") },
  { key: "active", label: N_("Active") },
  { key: "closed", label: N_("Closed") },
  { key: "all", label: N_("All") },
];

const MOVE_LABEL: Record<Move, string> = {
  provisioning: N_("Start Provisioning"),
  active: N_("Mark Active"),
  rejected: N_("Reject"),
  cancelled: N_("Cancel Request"),
  deprovisioned: N_("Deprovision"),
};

function inFilter(status: InstanceRequestStatus, filter: Filter): boolean {
  if (filter === "all") return true;
  if (filter === "open") return OPEN_INSTANCE_STATUSES.includes(status);
  if (filter === "active") return status === "active";
  return !OPEN_INSTANCE_STATUSES.includes(status) && status !== "active";
}

const isWebAddress = (value: string) => /^https?:\/\/[^\s/]+/i.test(value);

function MoveSheet({
  request,
  move,
  onClose,
  onMove,
}: {
  request: StaffInstanceRequest | null;
  move: Move | null;
  onClose: () => void;
  onMove: (id: string, input: InstanceStatusInput) => Promise<void>;
}) {
  const t = useT();
  const [address, setAddress] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  if (!request || !move) {
    return (
      <Sheet
        open={false}
        onOpenChange={onClose}
        title={t("Update Request")}
        centered
      >
        {null}
      </Sheet>
    );
  }
  const needsAddress = move === "active";
  const needsNote = move === "rejected";
  const addressTyped = address.trim();
  const addressBad = needsAddress && !isWebAddress(addressTyped);
  const noteMissing = needsNote && note.trim() === "";
  const valid = !addressBad && !noteMissing;
  return (
    <Sheet
      open
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t(MOVE_LABEL[move])}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!valid || busy) return;
          setBusy(true);
          const input: InstanceStatusInput = { status: move };
          if (needsAddress) input.instance_url = addressTyped;
          if (note.trim()) input.note = note.trim();
          onMove(request.id, input).finally(() => setBusy(false));
        }}
      >
        <p className="text-body text-text-2">
          {t("{name} asked for an instance. They are told about this change.", {
            name: request.requester.display_name,
          })}
        </p>
        {needsAddress ? (
          <Input
            kind="text"
            inputMode="url"
            aria-label={t("Instance address")}
            placeholder="https://"
            value={address}
            onChange={(e) => setAddress(e.target.value)}
            error={
              address && addressBad
                ? t("Use an address that starts with http:// or https://")
                : undefined
            }
          />
        ) : null}
        <Input
          kind="textarea"
          aria-label={needsNote ? t("Reason") : t("Note to the requester")}
          placeholder={
            needsNote ? t("Say why") : t("Note to the requester (optional)")
          }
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
            disabled={!valid}
            loading={busy}
          >
            {t("Confirm")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function QueueRow({
  request,
  onMove,
}: {
  request: StaffInstanceRequest;
  onMove: (move: Move) => void;
}) {
  const t = useT();
  const moves = INSTANCE_MOVES[request.status];
  return (
    <li
      data-testid="instance-row"
      className="flex flex-col gap-2 border-b border-border py-4 last:border-b-0 md:flex-row md:items-start md:gap-4"
    >
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex items-center gap-2">
          <span className="min-w-0 truncate text-body font-semibold text-text">
            {request.requester.display_name}
          </span>
          <InstanceStatusPill status={request.status} />
        </div>
        <span className="truncate text-caption text-text-2">
          {t("@{username} · {email} · requested {ago}", {
            username: request.requester.username,
            email: request.requester.email,
            ago: formatAgoPhrase(request.created_at),
          })}
        </span>
        {request.notes ? (
          <p className="whitespace-pre-line break-words text-body text-text">
            {request.notes}
          </p>
        ) : null}
        {request.staff_note ? (
          <p className="break-words text-caption text-text-2">
            {t("Told the requester: {note}", { note: request.staff_note })}
          </p>
        ) : null}
        {request.instance_url ? (
          <a
            href={request.instance_url}
            target="_blank"
            rel="noreferrer"
            className="w-fit max-w-full cursor-pointer break-all text-caption font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
          >
            {request.instance_url}
          </a>
        ) : null}
      </div>
      {moves.length > 0 ? (
        <div className="flex flex-wrap gap-2 md:max-w-sm md:shrink-0 md:justify-end">
          {moves.map((move) => (
            <Button
              key={move}
              kind="secondary"
              size="sm"
              onClick={() => onMove(move)}
            >
              {t(MOVE_LABEL[move])}
            </Button>
          ))}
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

export function InstanceRequestsView() {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const queue = useInstanceQueue();
  const [filter, setFilter] = useState<Filter>("open");
  const [moving, setMoving] = useState<{
    request: StaffInstanceRequest;
    move: Move;
  } | null>(null);

  const shown = useMemo(
    () => queue.items.filter((r) => inFilter(r.status, filter)),
    [queue.items, filter],
  );

  const onMove = async (id: string, input: InstanceStatusInput) => {
    try {
      await queue.setStatus(id, input);
      setMoving(null);
      showToast({
        kind: "success",
        message: tNow("Request updated. The requester is told."),
      });
    } catch {
      setMoving(null);
      showToast({
        kind: "error",
        message: N_("Couldn’t update the request — try again."),
      });
      void queue.reload();
    }
  };

  const state = queue.forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title={t("Instance requests are for Apparule staff")}
      body={t("Sign in with a staff account to work the queue.")}
    />
  ) : queue.error ? (
    <StatePanel
      kind="error"
      title={t("Couldn’t load the instance requests")}
      body={t("Check your connection and try again.")}
      actionLabel={t("Try Again")}
      onAction={() => void queue.reload()}
    />
  ) : !queue.loading && queue.items.length === 0 ? (
    <StatePanel
      kind="empty"
      title={t("No instance requests")}
      body={t("Requests for a hosted instance show up here.")}
    />
  ) : null;

  return (
    <AppPage>
      <PageHeader
        title={t("Instance Requests")}
        back={{
          label: N_("Back"),
          onBack: () => router.push("/dashboard/admin/moderation"),
        }}
      />
      {state && !queue.loading ? (
        <PageState>{state}</PageState>
      ) : (
        <>
          <PageToolbar label={t("Request lists")}>
            <div className="flex flex-wrap gap-2 px-page pt-3 md:px-0 md:pt-0">
              {FILTERS.map((item) => (
                <Chip
                  key={item.key}
                  kind={filter === item.key ? "selected" : "default"}
                  label={t(item.label)}
                  aria-pressed={filter === item.key}
                  onClick={() => setFilter(item.key)}
                />
              ))}
            </div>
          </PageToolbar>
          <PageBody>
            {queue.loading ? (
              <QueueSkeleton />
            ) : shown.length === 0 ? (
              <p
                role="status"
                data-state="empty"
                className="px-page py-4 text-body text-text-2 md:px-0"
              >
                {t("Nothing in this list.")}
              </p>
            ) : (
              <ul
                aria-label={t("Instance Requests")}
                className="px-page md:px-0"
              >
                {shown.map((request) => (
                  <QueueRow
                    key={request.id}
                    request={request}
                    onMove={(move) => setMoving({ request, move })}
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
              testId="instance-queue-footer"
            />
          </PageBody>
        </>
      )}
      <MoveSheet
        key={moving ? `${moving.request.id}:${moving.move}` : "none"}
        request={moving?.request ?? null}
        move={moving?.move ?? null}
        onClose={() => setMoving(null)}
        onMove={onMove}
      />
    </AppPage>
  );
}
