"use client";

// One client of the book (R21): who they are, their newest measurements in
// cm or in with Copy Measurements and Share (R9), how they were measured
// (shared from the client's account, typed by hand, or two photos taken on
// their behalf with height and optional weight, R38), the history of every
// session, and the client's orders with this designer.
import { SectionHead } from "@/components/ui/SectionHead";
import {
  LessCertainDot,
  LessCertainNote,
  PhotoEstimateNote,
} from "@/components/ui/AccuracyDisclaimer";
import { Chip } from "@/components/ui/Chip";
import { IconButton } from "@/components/ui/IconButton";
import { useMemo, useState } from "react";
import clsx from "clsx";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ChevronRight, Lock, Pencil, Trash2 } from "@/components/icons";
import { EmptyState } from "@/components/ui/EmptyState";
import { useCapture } from "@/controllers/use-capture";
import { useClient } from "@/controllers/use-client-book";
import { copyText } from "@/lib/copy-text";
import { useUnits } from "@/controllers/use-units";
import type {
  ClientDetail,
  ClientSession,
} from "@/models/entities/client-book";
import { MANUAL_TEMPLATES } from "@/models/entities/measurement";
import { vaultRepo } from "@/models/repositories/vault-repo";
import { Button } from "@/components/ui/Button";
import { DefaultAvatarArt } from "@/components/ui/DefaultAvatarArt";
import { ErrorState } from "@/components/ui/ErrorState";
import { measureLabel } from "@/components/ui/ManualMeasureRow";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { AppPage, PageBody, PageHeader, PageState } from "../../page-scaffold";
import { useToasts } from "../../toast-context";
import { CaptureFlow, type CaptureStage } from "../../vault/CaptureFlow";
import { CaptureOptionsDialog } from "../../vault/CaptureOptionsDialog";
import { ManualEntryDialog } from "../../vault/ManualEntryDialog";

import { swavesPasteText } from "../../vault/swaves-paste";
import { typedValues, valueText } from "../../vault/vault-data";
import { measureDraftScope, writeMeasureDraft } from "@/lib/measure-draft";
import { useAuth } from "@/auth/AuthContext";
import { ClientFormDialog } from "./ClientFormDialog";
import { AskConsentDialog } from "./AskConsentDialog";
import { SendCopyDialog } from "./SendCopyDialog";
import { ShareRequestDialog } from "./ShareRequestDialog";
import {
  accuracyNote,
  awaitsConsent,
  bodyLine,
  consentLabel,
  contactLine,
  measuredLine,
  ordersLine,
  sourceLabel,
} from "./client-book-data";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";
import { Sheet } from "@/components/ui/Sheet";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";

/** What the form opens with. A length the client took to the floor stays in their own set: copied, it would lose that mark. */
const clientTyped = (sessions: Parameters<typeof typedValues>[0]) => {
  const { cm, toFloor } = typedValues(sessions);
  return Object.fromEntries(
    Object.entries(cm).filter(([name]) => !toFloor.includes(name)),
  );
};

/** "in_progress" reads "In progress". */
const orderStatus = (status: string) =>
  status.charAt(0).toUpperCase() + status.slice(1).replace(/_/g, " ");

const DATE = () =>
  new Intl.DateTimeFormat(pickLocale("en-GB"), {
    day: "numeric",
    month: "short",
    year: "numeric",
  });

type Card =
  | null
  | "options"
  | "manual"
  | "edit"
  | "share"
  | "copy"
  | "consent"
  | "stop-copy"
  | "delete";

function Panel({
  title,
  children,
  actions,
  className,
}: {
  title: string;
  children: React.ReactNode;
  actions?: React.ReactNode;
  className?: string;
}) {
  return (
    <section
      aria-label={title}
      className={clsx("flex min-w-0 flex-col gap-3", className)}
    >
      <SectionHead variant="title" actions={actions} title={title} />
      {children}
    </section>
  );
}

function SharingPanel({
  client,
  onAsk,
  onStop,
  className,
}: {
  className?: string;
  client: ClientDetail;
  onAsk: () => void;
  onStop: () => void;
}) {
  const t = useT();
  const share = client.share;
  const active = share?.status === "active";
  const pending = share?.status === "pending";
  return (
    <Panel title={t("Apparule Account")} className={className}>
      <div
        data-testid="client-sharing"
        className="flex flex-col gap-3 rounded-card border border-border bg-bg-elev p-4"
      >
        <p className="text-body text-text-2">
          {active
            ? t(
                "@{username} shares their measurements with you. They update when @{username2} measures again.",
                { username: share.username, username2: share.username },
              )
            : pending
              ? share.requested_by === "designer"
                ? t(
                    "You asked @{username} to share. Their measurements show once they agree.",
                    { username: share.username },
                  )
                : t("@{username} is waiting for you.", {
                    username: share.username,
                  })
              : share
                ? t(
                    "@{username} stopped sharing. Ask again to see their measurements.",
                    { username: share.username },
                  )
                : t(
                    "Link their Apparule account to see their measurements, with their consent. They can stop at any time.",
                  )}
        </p>
        {active || pending ? (
          <Button
            kind="secondary"
            size="sm"
            className="self-start"
            onClick={onStop}
            data-testid="share-stop"
          >
            {active
              ? t("Stop Reading Their Measurements")
              : t("Cancel Request")}
          </Button>
        ) : (
          <Button
            kind="secondary"
            size="sm"
            className="self-start"
            onClick={onAsk}
            data-testid="share-open"
          >
            {t("Ask to Share Measurements")}
          </Button>
        )}
      </div>
    </Panel>
  );
}

/** Whether a client's own Apparule account stands in for a consent link (an active share). */
const hasAccount = (client: ClientDetail) => client.share?.status === "active";

function ConsentPanel({
  client,
  onAsk,
  onCancel,
  className,
}: {
  client: ClientDetail;
  onAsk: () => void;
  onCancel: () => void;
  className?: string;
}) {
  const t = useT();
  const consent = client.consent;
  const name = client.name;
  const date = (iso: string | null) =>
    iso ? DATE().format(new Date(iso)) : "";
  const line = !consent
    ? t(
        "Ask {name} to agree by link before you keep their measurements. They need no account.",
        { name },
      )
    : consent.state === "pending"
      ? t("Waiting for {name}. The link works until {date}.", {
          name,
          date: date(consent.expires_at),
        })
      : consent.state === "granted"
        ? consent.answered_by === "parent"
          ? t("{name}’s parent or guardian agreed on {date}.", {
              name,
              date: date(consent.decided_at),
            })
          : t("{name} agreed on {date}.", {
              name,
              date: date(consent.decided_at),
            })
        : consent.state === "declined"
          ? t("{name} declined on {date}. Nothing is kept for them.", {
              name,
              date: date(consent.decided_at),
            })
          : consent.state === "withdrawn"
            ? t(
                "{name} withdrew consent on {date}. Their measurements were deleted.",
                { name, date: date(consent.withdrawn_at) },
              )
            : consent.state === "needs_agreement"
              ? t(
                  "{name} needs to agree again before you measure or send. Ask them for consent.",
                  { name },
                )
              : consent.state === "suspended"
                ? t(
                    "Apparule is reviewing {name}’s consent. Nothing can be measured or sent until that is settled.",
                    { name },
                  )
                : t(
                    "The link ran out before {name} answered. You can ask again.",
                    {
                      name,
                    },
                  );
  return (
    <Panel title={t("Consent")} className={className}>
      <div
        data-testid="client-consent-panel"
        className="flex flex-col gap-3 rounded-card border border-border bg-bg-elev p-4"
      >
        <span
          data-testid="client-consent-state"
          className="self-start rounded-pill bg-accent-tint px-2 py-0.5 text-micro font-semibold text-accent"
        >
          {consent ? consentLabel(consent.state) : t("Not asked")}
        </span>
        <p className="text-body text-text-2">{line}</p>
        {consent?.ask_again_after ? (
          <p className="text-body text-text-2" data-testid="consent-ask-after">
            {t("You can ask again after {date}.", {
              date: date(consent.ask_again_after),
            })}
          </p>
        ) : null}
        {consent?.state !== "granted" &&
        consent?.state !== "suspended" &&
        !consent?.ask_again_after ? (
          <div className="flex flex-wrap gap-2">
            <Button
              kind="secondary"
              size="sm"
              onClick={onAsk}
              data-testid="consent-ask"
            >
              {consent ? t("Ask Again") : t("Ask for Consent")}
            </Button>
            {consent?.state === "pending" ? (
              <Button
                kind="ghost"
                size="sm"
                onClick={onCancel}
                data-testid="consent-cancel"
              >
                {t("Cancel Request")}
              </Button>
            ) : null}
          </div>
        ) : null}
      </div>
    </Panel>
  );
}

function HistoryRow({
  session,
  system,
  onDelete,
}: {
  session: ClientSession;
  system: "metric" | "imperial";
  onDelete: () => void;
}) {
  const t = useT();
  const body = bodyLine(session, system);
  const note = accuracyNote(session);
  return (
    <li
      data-testid="client-session"
      className="flex min-h-14 items-center gap-3 border-b border-border py-3"
    >
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-body text-text">
          {DATE().format(new Date(session.created_at))} · {sourceLabel(session)}
        </span>
        <span className="text-micro text-text-2">
          {session.measurements.length} {t("measures")}
          {body ? ` · ${body}` : ""}
          {session.status === "pending_save" ? ` · ${t("not saved")}` : ""}
        </span>
        {note ? (
          <span className="text-micro text-warn-text">{note}</span>
        ) : null}
      </span>
      {session.source === "tailor" ? (
        <IconButton
          size="sm"
          type="button"
          onClick={onDelete}
          aria-label={t("Delete the {date} session", {
            date: DATE().format(new Date(session.created_at)),
          })}
          tone="muted"
          className="shrink-0"
        >
          <Trash2 size={18} aria-hidden />
        </IconButton>
      ) : null}
    </li>
  );
}

/** The loading frame: the loaded page's profile card, measures rows and history. */
export function ClientDetailSkeleton() {
  const t = useT();
  return (
    <div
      aria-busy="true"
      data-testid="client-loading"
      className="grid gap-x-9 gap-y-6 px-page md:px-0 min-[900px]:grid-cols-[minmax(0,360px)_minmax(0,1fr)]"
    >
      <span className="sr-only">{t("Loading the client")}</span>
      <div aria-hidden className="flex flex-col gap-6">
        <div className="flex items-center gap-4 rounded-card border border-border p-4">
          <SkeletonBlock className="size-14 shrink-0 rounded-pill" />
          <span className="flex flex-1 flex-col gap-2">
            <SkeletonBlock className="h-4 w-36 rounded-card" />
            <SkeletonBlock className="h-3 w-24 rounded-card" />
          </span>
        </div>
        <SkeletonBlock className="h-28 w-full rounded-card" />
      </div>
      <div aria-hidden className="flex flex-col gap-2">
        {Array.from({ length: 9 }, (_, i) => (
          <div
            key={i}
            className="flex min-h-[46px] items-center justify-between border-b border-border py-3"
          >
            <SkeletonBlock className="h-3.5 w-32 rounded-card" />
            <SkeletonBlock className="h-3.5 w-16 rounded-card" />
          </div>
        ))}
      </div>
    </div>
  );
}

export function ClientDetailView({ clientId }: { clientId: string }) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const client = useClient(clientId);
  const units = useUnits();
  const { showToast } = useToasts();
  const [card, setCard] = useState<Card>(null);
  const [stage, setStage] = useState<CaptureStage>(null);
  const [dismissedId, setDismissedId] = useState<string | null>(null);

  const capture = useCapture(() => {
    showToast({ kind: "success", message: N_("Saved to the client’s book") });
    client.reload();
  }, clientId);
  const pending = capture.pending;

  const detail = client.detail;
  const template = detail?.template ?? "women";
  const unit: "cm" | "in" = units.system === "metric" ? "cm" : "in";
  const values = useMemo(
    () => new Map((detail?.latest ?? []).map((m) => [m.name, m])),
    [detail?.latest],
  );
  // The API files typed rows as "pipeline" too: the value's session says how it was taken.
  const readFromPhotos = (detail?.latest ?? []).some(
    (m) =>
      m.source === "pipeline" &&
      detail?.sessions.find((x) => x.id === m.session_id)?.method !== "manual",
  );
  const swavesText = swavesPasteText([...values.values()], unit, template);
  const notForSwaves = [...values.values()].filter((m) => m.to_floor);
  const back = {
    label: N_("Back"),
    onBack: () => router.push("/dashboard/studio/clients"),
  };

  if (client.loading) {
    return (
      <AppPage>
        <PageHeader title={t("Client")} back={back} />
        <PageBody>
          <ClientDetailSkeleton />
        </PageBody>
      </AppPage>
    );
  }
  if (client.notFound) {
    return (
      <AppPage className="px-page">
        <PageHeader title={t("Client")} back={back} />
        <PageState>
          <EmptyState
            context="profile"
            icon={Lock}
            title={t("This client isn’t available")}
            line={t("It may have been removed.")}
            ctaLabel={t("Back to Clients")}
            onCta={() => router.push("/dashboard/studio/clients")}
          />
        </PageState>
      </AppPage>
    );
  }
  if (client.error || !detail) {
    return (
      <AppPage className="px-page">
        <PageHeader title={t("Client")} back={back} />
        <PageState>
          <ErrorState
            title={t("Couldn’t load this client")}
            onRetry={() => client.reload()}
          />
        </PageState>
      </AppPage>
    );
  }

  const copyForSwaves = () => {
    void copyText(swavesText).catch(() => {});
    showToast({ kind: "success", message: N_("Measurements copied.") });
  };
  const share = () => {
    if (typeof navigator.share === "function") {
      void navigator.share({ text: swavesText }).catch(() => {});
      return;
    }
    void copyText(swavesText).catch(() => {});
    showToast({ kind: "neutral", message: N_("Measurements copied") });
  };
  const lastHeight =
    detail.sessions.find((s) => s.input_height_cm !== null)?.input_height_cm ??
    null;

  const askedMeasures =
    detail.latest.length > 0
      ? detail.latest.map((m) => m.name)
      : MANUAL_TEMPLATES[template].map((m) => m.name);
  const waiting = awaitsConsent(detail);

  const fail = (message: string) => () => showToast({ kind: "error", message });

  const dialogs = (
    <>
      <CaptureOptionsDialog
        open={card === "options"}
        onOpenChange={(open) => setCard(open ? "options" : null)}
        onPick={(mode) => {
          if (mode === "manual-entry") setCard("manual");
          else {
            setCard(null);
            setStage("photos");
          }
        }}
      />
      {card === "manual" ? (
        <ManualEntryDialog
          open
          onOpenChange={(open) => setCard(open ? "manual" : null)}
          template={template}
          system={units.system}
          onSystemChange={units.setSystem}
          initialValuesCm={clientTyped(detail.sessions)}
          initialHeightCm={lastHeight}
          forClient
          draftScope={measureDraftScope(account?.id, detail.id)}
          typedAt={typedValues(detail.sessions).at}
          onSave={async ({ measurements, heightCm, weightKg }) => {
            await client.addManual(measurements, { heightCm, weightKg });
            showToast({
              kind: "success",
              message: N_("Saved to the client’s book"),
            });
          }}
        />
      ) : null}
      <CaptureFlow
        stage={stage}
        onStageChange={setStage}
        capture={capture}
        system={units.system}
        onSystemChange={units.setSystem}
        initialHeightCm={lastHeight}
        onHeightChosen={() => {}}
        onEnterManually={() => setCard("manual")}
        clientName={detail.name}
      />
      {pending ? (
        <Sheet
          centered
          bare
          open={stage === null && dismissedId !== pending.id}
          onOpenChange={(open) => {
            if (!open) setDismissedId(pending.id);
          }}
          title={t("Save These Measurements?")}
          size="narrow"
          testId="client-capture-review"
        >
          <PhotoEstimateNote className="px-page pb-2" />
          <LessCertainNote
            values={pending.measurements}
            className="px-page pb-2"
          />
          <ul className="flex max-h-[min(420px,calc(100dvh-280px))] flex-col overflow-y-auto px-page">
            {pending.measurements.map((m) => (
              <li
                key={m.id}
                className="flex min-h-[46px] items-center justify-between border-b border-border py-3 text-body"
              >
                <span className="flex items-center gap-2 text-text">
                  {measureLabel(m)}
                  {m.less_certain ? <LessCertainDot /> : null}
                </span>
                <span className="tabular-nums text-text-2">
                  {valueText(m.value_cm, units.system)}
                </span>
              </li>
            ))}
          </ul>
          <div className="grid grid-cols-2 gap-4 border-t border-border p-4">
            <Button
              kind="secondary"
              onClick={() => {
                void capture.retake().then(() => setStage("photos"));
              }}
            >
              {t("Retake")}
            </Button>
            <Button
              kind="primary"
              loading={capture.phase === "saving"}
              data-testid="client-capture-save"
              onClick={() => {
                void capture.save();
              }}
            >
              {t("Save")}
            </Button>
          </div>
        </Sheet>
      ) : null}
      {card === "edit" ? (
        <ClientFormDialog
          open
          onOpenChange={(open) => setCard(open ? "edit" : null)}
          title={t("Edit Client")}
          actionLabel={t("Save Client")}
          initial={{
            name: detail.name,
            contact: detail.contact,
            notes: detail.notes,
            template: detail.template,
          }}
          onSave={async (input) => {
            await client.update(input);
          }}
        />
      ) : null}
      {card === "share" ? (
        <ShareRequestDialog
          open
          onOpenChange={(open) => setCard(open ? "share" : null)}
          clientName={detail.name}
          onAsk={async (username) => {
            await client.requestShare(username);
            showToast({ kind: "success", message: N_("Request sent") });
          }}
        />
      ) : null}
      {card === "consent" ? (
        <AskConsentDialog
          open
          onOpenChange={(open) => setCard(open ? "consent" : null)}
          clientName={detail.name}
          contact={detail.contact}
          measures={askedMeasures}
          onSend={async (measures) => {
            await client.askConsent(measures);
            showToast({ kind: "success", message: N_("Request sent") });
          }}
        />
      ) : null}
      {card === "copy" ? (
        <SendCopyDialog
          open
          onOpenChange={(open) => setCard(open ? "copy" : null)}
          clientName={detail.name}
          contact={detail.contact}
          onSend={async () => {
            await client.sendCopy();
            showToast({ kind: "success", message: N_("Copy sent") });
          }}
        />
      ) : null}
      <ConfirmDialog
        open={card === "stop-copy"}
        onOpenChange={(open) => setCard(open ? "stop-copy" : null)}
        title={t("Stop Sharing Their Copy?")}
        body={t(
          "Links already sent to {name} stop showing their measurements. You can send a new copy any time.",
          { name: detail.name },
        )}
        cancelLabel={t("Keep")}
        confirmLabel={t("Stop Sharing")}
        destructive
        testId="client-stop-copy-dialog"
        confirmTestId="client-stop-copy-confirm"
        onConfirm={() =>
          client.revokeCopies().then(
            () => {
              setCard(null);
              showToast({
                kind: "success",
                message: N_("Sharing stopped"),
              });
            },
            fail(N_("Couldn’t stop sharing — try again.")),
          )
        }
      />
      <ConfirmDialog
        open={card === "delete"}
        onOpenChange={(open) => setCard(open ? "delete" : null)}
        title={t("Delete This Client?")}
        body={`${detail.name} ${t(
          "and every measurement you took for them are deleted. Their own Apparule account is not touched.",
        )}`}
        cancelLabel={t("Keep")}
        confirmLabel={t("Delete")}
        destructive
        testId="client-delete-dialog"
        confirmTestId="client-delete-confirm"
        onConfirm={() =>
          client.remove().then(() => {
            writeMeasureDraft(measureDraftScope(account?.id, clientId), null);
            router.push("/dashboard/studio/clients");
          }, fail("Couldn’t delete the client"))
        }
      />
    </>
  );

  const metrics = MANUAL_TEMPLATES[template];
  return (
    <AppPage>
      <PageHeader
        title={detail.name}
        back={back}
        actions={
          <Button
            kind="secondary"
            size="sm"
            onClick={() => setCard("edit")}
            data-testid="client-edit"
          >
            <Pencil size={16} aria-hidden /> {t("Edit")}
          </Button>
        }
      />
      <PageBody className="px-page pb-32 md:px-0">
        <div className="grid gap-x-9 gap-y-8 min-[900px]:grid-cols-[minmax(0,360px)_minmax(0,1fr)]">
          <div className="flex min-w-0 flex-col gap-8 max-[899px]:contents">
            <div
              data-testid="client-card"
              className="flex flex-col gap-3 rounded-card border border-border bg-bg-elev p-4 max-[899px]:order-1"
            >
              <div className="flex items-center gap-4">
                <span aria-hidden className="size-14 shrink-0">
                  <DefaultAvatarArt />
                </span>
                <span className="flex min-w-0 flex-col">
                  <span className="truncate text-body-lg font-semibold text-text">
                    {detail.name}
                  </span>
                  <span className="truncate text-body text-text-2">
                    {contactLine(detail)}
                  </span>
                  <span className="text-micro text-text-2">
                    {measuredLine(detail)} · {ordersLine(detail.order_count)}
                  </span>
                </span>
              </div>
              {detail.notes.trim() ? (
                <p className="whitespace-pre-line text-body text-text-2">
                  {detail.notes}
                </p>
              ) : null}
              <Button
                kind="quietDanger"
                size="sm"
                className="self-start"
                onClick={() => setCard("delete")}
              >
                {t("Delete Client")}
              </Button>
            </div>
            <SharingPanel
              className="max-[899px]:order-4"
              client={detail}
              onAsk={() => setCard("share")}
              onStop={() =>
                void client
                  .stopShare()
                  .catch(fail("Couldn’t change the sharing"))
              }
            />
            {hasAccount(detail) ? null : (
              <ConsentPanel
                className="max-[899px]:order-4"
                client={detail}
                onAsk={() => setCard("consent")}
                onCancel={() =>
                  void client.cancelConsent().then(
                    () =>
                      showToast({
                        kind: "neutral",
                        message: N_("Request cancelled"),
                      }),
                    fail(N_("Couldn’t change the request — try again.")),
                  )
                }
              />
            )}
            <Panel title={t("Orders")} className="max-[899px]:order-5">
              {detail.orders.length === 0 ? (
                <p className="text-body text-text-2">
                  {detail.share?.status === "active"
                    ? t("No orders with this client yet.")
                    : t(
                        "Orders show here once the client links their Apparule account.",
                      )}
                </p>
              ) : (
                <ul data-testid="client-orders">
                  {detail.orders.map((order) => (
                    <li key={order.id}>
                      <Link
                        href={`/dashboard/orders/${order.id}`}
                        className="flex min-h-14 cursor-pointer items-center gap-3 border-b border-border py-3 transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none"
                      >
                        <span className="flex min-w-0 flex-1 flex-col">
                          <span className="truncate text-body text-text">
                            {order.caption || order.order_number}
                          </span>
                          <span className="text-micro text-text-2">
                            {order.order_number} · {orderStatus(order.status)}
                          </span>
                        </span>
                        <ChevronRight
                          size={18}
                          aria-hidden
                          className="shrink-0 text-text-2"
                        />
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </Panel>
          </div>

          <div className="flex min-w-0 flex-col gap-8 max-[899px]:contents">
            <Panel
              className="max-[899px]:order-2"
              title={t("Measurements")}
              actions={
                <div role="group" aria-label={t("Unit")} className="flex gap-1">
                  <Chip
                    kind={units.system === "imperial" ? "selected" : "default"}
                    onClick={() => units.setSystem("imperial")}
                    aria-label={t("Inches")}
                    label={t("in")}
                  />
                  <Chip
                    kind={units.system === "metric" ? "selected" : "default"}
                    onClick={() => units.setSystem("metric")}
                    aria-label={t("Centimetres")}
                    label={t("cm")}
                  />
                </div>
              }
            >
              {readFromPhotos ? <PhotoEstimateNote className="px-1" /> : null}
              <LessCertainNote values={values.values()} className="px-1" />
              <ul data-testid="client-measures">
                {metrics.map((metric) => (
                  <li
                    key={metric.name}
                    className="flex min-h-[46px] items-center gap-2 border-b border-border px-1 py-3"
                  >
                    <span className="text-body text-text">
                      {measureLabel(values.get(metric.name) ?? metric)}
                    </span>
                    {values.get(metric.name)?.less_certain ? (
                      <LessCertainDot />
                    ) : null}
                    <span className="grow" />
                    <span className="text-body tabular-nums text-text-2">
                      {values.has(metric.name)
                        ? valueText(
                            values.get(metric.name)?.value_cm,
                            units.system,
                          )
                        : t("Not measured yet")}
                    </span>
                  </li>
                ))}
              </ul>
              <div className="flex flex-wrap items-center gap-3">
                <Button
                  kind="primary"
                  disabled={waiting}
                  onClick={() => setCard("options")}
                  data-testid="client-measure"
                >
                  {detail.latest.length === 0
                    ? t("Take Measurements")
                    : t("Measure Again")}
                </Button>
              </div>
              {waiting ? (
                <p
                  data-testid="client-consent-required"
                  className="text-caption text-text-2"
                >
                  {t(
                    "{name} hasn’t agreed yet. They can agree from the link you sent.",
                    { name: detail.name },
                  )}
                </p>
              ) : null}
              {swavesText ? (
                <div className="-ms-3 flex flex-wrap items-center gap-x-2">
                  <Button
                    kind="ghost"
                    data-testid="client-copy-swaves"
                    onClick={copyForSwaves}
                  >
                    {t("Copy Measurements")}
                  </Button>
                  <Button
                    kind="ghost"
                    data-testid="client-share"
                    onClick={share}
                  >
                    {t("Share Measurements")}
                  </Button>
                  <Button
                    kind="ghost"
                    disabled={waiting}
                    data-testid="client-send-copy"
                    onClick={() => setCard("copy")}
                  >
                    {t("Send Their Copy")}
                  </Button>
                  <Button
                    kind="ghost"
                    data-testid="client-stop-copy"
                    onClick={() => setCard("stop-copy")}
                  >
                    {t("Stop Sharing")}
                  </Button>
                </div>
              ) : null}
              {swavesText && notForSwaves.length > 0 ? (
                <p
                  data-testid="client-swaves-left-out"
                  className="text-caption text-text-2"
                >
                  {t("Left out: {names}", {
                    names: notForSwaves.map(measureLabel).join(" · "),
                  })}
                </p>
              ) : null}
            </Panel>

            <Panel title={t("History")} className="max-[899px]:order-3">
              {detail.sessions.length === 0 ? (
                <p className="text-body text-text-2">
                  {t(
                    "Nothing measured yet. Take measurements or ask the client to share theirs.",
                  )}
                </p>
              ) : (
                <ul data-testid="client-history">
                  {detail.sessions.map((session) => (
                    <HistoryRow
                      key={session.id}
                      session={session}
                      system={units.system}
                      onDelete={() =>
                        void vaultRepo.deleteSession(session.id).then(() => {
                          client.reload();
                          showToast({
                            kind: "neutral",
                            message: N_("Session deleted"),
                          });
                        }, fail("Couldn’t delete the session"))
                      }
                    />
                  ))}
                </ul>
              )}
            </Panel>
          </div>
        </div>
      </PageBody>
      {dialogs}
    </AppPage>
  );
}
