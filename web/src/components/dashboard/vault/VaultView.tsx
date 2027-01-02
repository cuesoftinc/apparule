"use client";

// B4 — Measurement vault (Figma file A, Web pages 07) on the desktop page
// scaffold: from 744 the title "Vault" with Help sits left (no back arrow,
// the rail opens it), the 3D Body column stacks over the Measurements column
// and the two sit side by side from 900; empty and error centre in the space
// left. Under 744 the phone header (back, Your Measurements, Help) stands.
// The capture flow, manual entry, history and height cards open on top.
// Render-only over useVault, useCapture and useUnits.
import { Pressable } from "@/components/ui/Pressable";
import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { useCapture } from "@/controllers/use-capture";
import { useUnits } from "@/controllers/use-units";
import { useVault } from "@/controllers/use-vault";
import { measureDraftScope } from "@/lib/measure-draft";
import { accountRepo } from "@/models/repositories/account-repo";
import type { MeasurementSession } from "@/models";
import { freshnessOf, MANUAL_TEMPLATES } from "@/models";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { Body3D } from "@/components/body-viewer/Body3D";
import { MoreMenu } from "@/components/ui/MoreMenu";
import { IconButton } from "@/components/ui/IconButton";
import { Share2 } from "@/components/icons";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { useToasts } from "../toast-context";
import { BodyPanel } from "./BodyPanel";
import { CaptureFlow, type CaptureStage } from "./CaptureFlow";
import { CaptureOptionsDialog } from "./CaptureOptionsDialog";
import { EditHeightDialog } from "./HeightDialogs";
import { HistoryDialog, sessionSummary } from "./HistoryDialog";
import { ManualEntryDialog } from "./ManualEntryDialog";
import { swavesPasteText } from "./swaves-paste";
import { MeasurementsPanel, VaultHelpLink } from "./MeasurementsPanel";
import { VaultSkeleton } from "./VaultSkeleton";
import {
  completeSessions,
  currentMeasurements,
  latestByName,
  heightSuspect,
  isLow,
  measuredPhrase,
  typedValues,
  weightMissing,
  withTyped,
} from "./vault-data";
import { slowDownMessage } from "@/lib/slow-down";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

type Card = null | "options" | "manual" | "history" | "edit-height";

/**
 * The empty line never leaves a word alone on its last line, and from 744,
 * where the content area is wide, it reads on one line.
 */
const VAULT_EMPTY_LINE = "[&>p]:text-balance md:[&>p]:max-w-none";

export interface VaultViewProps {
  /** M-11: the Create chooser hands off with the options card open. */
  initialSheet?: "options" | null;
  /** R6 and R13: the Measure tab is the vault's home, with Measure Again and the history on the page. */
  mode?: "vault" | "measure";
  /** The Measure tab's slot for the person's own 3D body. */
  bodySlot?: ReactNode;
  /** R7: where a saved capture goes back to (Try On or Order sent the person here). */
  returnTo?: string | null;
}

/** Only an in-app path is a place to return to. */
export function safeReturnTo(next: string | null | undefined): string | null {
  return next && next.startsWith("/") && !next.startsWith("//") ? next : null;
}

export function VaultView({
  initialSheet = null,
  mode = "vault",
  bodySlot,
  returnTo = null,
}: VaultViewProps) {
  const t = useT();
  const measure = mode === "measure";
  const backTo = safeReturnTo(returnTo);
  const { account, refreshAccount } = useAuth();
  const router = useRouter();
  const vault = useVault();
  const units = useUnits();
  const { showToast } = useToasts();
  const [card, setCard] = useState<Card>(initialSheet);
  const [stage, setStage] = useState<CaptureStage>(null);
  const [tab, setTab] = useState<MeasurementTemplate | null>(null);
  const [viewId, setViewId] = useState<string | null>(null);
  const [savingPending, setSavingPending] = useState(false);

  const capture = useCapture(() => {
    showToast({ kind: "success", message: N_("Saved to your vault") });
    void vault.refresh();
    if (backTo) router.push(backTo);
  });
  // The vault's copy of an unsaved result is the newer one: it is read again when the measurement set changes.
  const held = capture.pending;
  const pending =
    held && (vault.sessions.find((s) => s.id === held.id) ?? held);

  // A result measured but not saved before a reload is shown again, once.
  const restored = useRef(false);
  const { restore } = capture;
  useEffect(() => {
    if (restored.current || vault.loading) return;
    restored.current = true;
    const unsaved = vault.sessions.find((s) => s.status === "pending_save");
    if (unsaved) restore(unsaved);
  }, [vault.loading, vault.sessions, restore]);

  const complete = useMemo(
    () => completeSessions(vault.sessions),
    [vault.sessions],
  );
  const template: MeasurementTemplate =
    tab ?? account?.measurement_template ?? "women";
  const selected = complete.find((s) => s.id === viewId) ?? null;
  const onShow: MeasurementSession | null =
    pending ?? selected ?? complete[0] ?? null;

  // The page shows the pending scan, a chosen session, or the newest value
  // of every field across the vault.
  const values = useMemo(
    () => latestByName(pending ? [pending] : selected ? [selected] : complete),
    [pending, selected, complete],
  );
  // A scan builds the body; so does a tape entry once it carries a height (R130).
  const buildsBody = (s: MeasurementSession) =>
    s.method !== "manual" || s.input_height_cm !== null;
  const bodySession =
    onShow && buildsBody(onShow) ? onShow : (complete.find(buildsBody) ?? null);
  const lastSessionHeight =
    complete.find((s) => s.input_height_cm !== null)?.input_height_cm ?? null;
  const knownHeight = units.heightCm ?? lastSessionHeight;

  const swavesText = swavesPasteText(
    withTyped(values.values(), complete),
    units.system === "metric" ? "cm" : "in",
    template,
    true,
  );

  const confidence =
    onShow && onShow.method !== "manual"
      ? {
          // the rows that carry the dot, no more: a set can hold measures the list on show leaves out
          lowCount: MANUAL_TEMPLATES[template].filter(({ name }) => {
            const m = values.get(name);
            return m !== undefined && isLow(m);
          }).length,
        }
      : null;

  // Saves of the measurement set run one after another, so the last choice is the one that stays; `list` is the last one saved here.
  const listSaves = useRef<{
    running: Promise<unknown>;
    list: MeasurementTemplate | null;
    taps: number;
  }>({ running: Promise.resolve(), list: null, taps: 0 });

  /** A scan or a tape session reads against the profile's measurement set. */
  const ensureTemplate = (list = template): Promise<boolean> => {
    const saves = listSaves.current;
    const save = saves.running.then(async () => {
      if ((saves.list ?? account?.measurement_template) === list) return true;
      try {
        await accountRepo.updateMe({ measurement_template: list });
        saves.list = list;
        await refreshAccount();
        return true;
      } catch {
        showToast({ kind: "error", message: N_("Couldn’t save your choice") });
        return saves.list === list;
      }
    });
    saves.running = save;
    return save;
  };

  /** The chosen set is the person's list, which orders follow; which photo readings count depends on it. */
  const chooseTemplate = async (list: MeasurementTemplate) => {
    setTab(list);
    const tap = ++listSaves.current.taps;
    const saved = await ensureTemplate(list);
    if (tap !== listSaves.current.taps) return;
    if (!saved) setTab(listSaves.current.list);
    else await vault.refresh();
  };

  const exportSession = (session: MeasurementSession, format: "csv" | "pdf") =>
    vault
      .exportSession(
        session.id,
        format,
        units.system === "metric" ? "cm" : "in",
      )
      .then(
        ({ url }) => {
          const anchor = document.createElement("a");
          anchor.href = url;
          anchor.download = `apparule-session-${new Date(session.created_at)
            .toISOString()
            .slice(0, 10)}.${format}`;
          document.body.appendChild(anchor);
          anchor.click();
          anchor.remove();
          showToast({
            kind: "success",
            message: tNow("Exporting session as {format}", {
              format: format.toUpperCase(),
            }),
          });
        },
        (error: unknown) => {
          const slowDown = slowDownMessage(error, "exports");
          showToast(
            slowDown
              ? { kind: "error", message: slowDown }
              : {
                  kind: "error",
                  message: N_("Couldn’t export the session"),
                  onRetry: () => void exportSession(session, format),
                },
          );
        },
      );

  const retake = async () => {
    if (pending) await capture.retake();
    setCard("options");
  };

  const back = () => router.back();
  const accountName = account?.display_name ?? tNow("You");
  const measuredLabel = onShow ? measuredPhrase(onShow.created_at) : "";
  const freshness = complete[0] ? freshnessOf(complete[0].created_at) : null;

  const dialogs = (
    <>
      <CaptureOptionsDialog
        open={card === "options"}
        onOpenChange={(open) => setCard(open ? "options" : null)}
        onPick={(mode) => {
          void ensureTemplate().then((ok) => {
            if (!ok) return;
            if (mode === "manual-entry") setCard("manual");
            else {
              setCard(null);
              setStage("photos");
            }
          });
        }}
      />
      {card === "manual" ? (
        <ManualEntryDialog
          open
          onOpenChange={(open) => setCard(open ? "manual" : null)}
          template={template}
          system={units.system}
          onSystemChange={units.setSystem}
          initialValuesCm={typedValues(complete).cm}
          initialToFloor={typedValues(complete).toFloor}
          initialHeightCm={knownHeight}
          draftScope={measureDraftScope(account?.id, "me")}
          typedAt={typedValues(complete).at}
          onSave={async ({ measurements, heightCm, weightKg }) => {
            await vault.addManualSession(measurements, { heightCm, weightKg });
            units.setHeightCm(heightCm);
            setViewId(null);
            showToast({ kind: "success", message: N_("Saved to your vault") });
            if (backTo) router.push(backTo);
          }}
        />
      ) : null}
      <CaptureFlow
        stage={stage}
        onStageChange={setStage}
        capture={capture}
        system={units.system}
        onSystemChange={units.setSystem}
        initialHeightCm={knownHeight}
        onHeightChosen={units.setHeightCm}
        onEnterManually={() => setCard("manual")}
      />
      <HistoryDialog
        open={card === "history"}
        onOpenChange={(open) => setCard(open ? "history" : null)}
        sessions={complete}
        more={vault.more}
        loading={vault.refreshing}
        system={units.system}
        activeId={complete[0]?.id ?? null}
        selectedId={viewId ?? complete[0]?.id ?? null}
        onSelect={(id) => setViewId(id === complete[0]?.id ? null : id)}
        onDelete={(session) =>
          vault.deleteSession(session.id).then(
            () => {
              if (viewId === session.id) setViewId(null);
              showToast({ kind: "neutral", message: N_("Session deleted") });
            },
            () =>
              showToast({
                kind: "error",
                message: N_("Couldn’t delete the session"),
              }),
          )
        }
        onExport={(session, format) => void exportSession(session, format)}
        template={template}
        onCorrect={(session, correction) =>
          vault.correctMeasurement(session.id, [correction]).then(() =>
            showToast({
              kind: "success",
              message: N_("Measurement corrected"),
            }),
          )
        }
      />
      {card === "edit-height" ? (
        <EditHeightDialog
          open
          onOpenChange={(open) => setCard(open ? "edit-height" : null)}
          system={units.system}
          onSystemChange={units.setSystem}
          initialCm={knownHeight}
          onSave={(cm) => {
            units.setHeightCm(cm);
            setCard(null);
            showToast({ kind: "success", message: N_("Height saved") });
          }}
        />
      ) : null}
    </>
  );

  const header = (
    <PageHeader
      title={measure ? t("Measure") : t("Vault")}
      back={{ onBack: back, hideFrom: "md" }}
      action={<VaultHelpLink className="-me-2 max-sm:hidden" />}
    />
  );

  if (vault.loading) {
    return (
      <AppPage className="px-page pb-32">
        {header}
        <PageBody>
          <VaultSkeleton />
        </PageBody>
        {dialogs}
      </AppPage>
    );
  }

  if (vault.error || (complete.length === 0 && !pending)) {
    return (
      <AppPage className="px-page">
        {header}
        <PageState>
          {vault.error ? (
            <ErrorState
              title={t("Couldn’t load your vault")}
              onRetry={() => void vault.reload()}
            />
          ) : (
            <EmptyState
              context="vault"
              ctaLabel={t("Get Measured")}
              onCta={() => setCard("options")}
              className={VAULT_EMPTY_LINE}
            />
          )}
        </PageState>
        {dialogs}
      </AppPage>
    );
  }

  return (
    <AppPage className="px-page pb-32">
      {header}
      <PageBody>
        <div className="grid gap-x-9 gap-y-4 md:gap-y-10 min-[900px]:grid-cols-[minmax(0,396px)_minmax(0,1fr)]">
          <BodyPanel
            accountName={accountName}
            avatarSrc={null}
            freshness={pending ? "fresh" : freshness}
            measuredLabel={measuredLabel}
            built={
              bodySession
                ? {
                    valuesCm: Object.fromEntries(
                      currentMeasurements(bodySession).map((m) => [
                        m.name,
                        m.value_cm,
                      ]),
                    ),
                    lessCertain: currentMeasurements(bodySession)
                      .filter((m) => m.less_certain)
                      .map((m) => m.name),
                    heightCm: knownHeight,
                    photoCount: bodySession.method === "manual" ? null : 2,
                    fromTape: bodySession.method === "manual",
                  }
                : { valuesCm: {}, heightCm: knownHeight, photoCount: null }
            }
            system={units.system}
            onRetake={() => void retake()}
            onEditHeight={() => setCard("edit-height")}
            retakeLabel={measure ? t("Measure Again") : t("Retake")}
            previewSlot={
              measure
                ? (bodySlot ?? (
                    <Body3D
                      refreshKey={bodySession?.id}
                      lookPicker
                      stageClassName="h-[min(62svh,480px)]"
                      onMeasure={() => setCard("options")}
                    />
                  ))
                : undefined
            }
            refreshKey={bodySession?.id}
            // The portrait needs a front photo: a tape entry has none.
            portrait={
              complete[0] !== undefined && complete[0].method !== "manual"
            }
            actions={
              swavesText ? (
                <>
                  <IconButton
                    tone="raised"
                    data-testid="vault-share"
                    aria-label={t("Share Measurements")}
                    onClick={() => {
                      const copy = () => {
                        void navigator.clipboard
                          .writeText(swavesText)
                          .catch(() => {});
                        showToast({
                          kind: "success",
                          message: N_("Measurements copied"),
                        });
                      };
                      if (typeof navigator.share !== "function") return copy();
                      // The share sheet is its own feedback; a share that fails copies instead.
                      void navigator
                        .share({ text: swavesText })
                        .catch((error: unknown) => {
                          if (
                            !(error instanceof DOMException) ||
                            error.name !== "AbortError"
                          ) {
                            copy();
                          }
                        });
                    }}
                  >
                    <Share2 size={24} aria-hidden />
                  </IconButton>
                  <MoreMenu
                    items={[
                      {
                        label: t("Copy Measurements"),
                        testId: "vault-copy-swaves",
                        onSelect: () => {
                          void navigator.clipboard
                            .writeText(swavesText)
                            .catch(() => {});
                          showToast({
                            kind: "success",
                            message: N_("Measurements copied."),
                          });
                        },
                      },
                    ]}
                  />
                </>
              ) : undefined
            }
          />
          <div className="flex min-w-0 flex-col gap-3">
            <MeasurementsPanel
              template={template}
              onTemplateChange={(list) => void chooseTemplate(list)}
              system={units.system}
              onSystemChange={units.setSystem}
              values={values}
              confidence={confidence}
              lessAccurate={onShow !== null && weightMissing(onShow)}
              heightSuspect={onShow !== null && heightSuspect(onShow)}
              onRowClick={() => {
                setCard("history");
                void vault.refresh();
              }}
              onMissingClick={
                pending
                  ? undefined
                  : () =>
                      void ensureTemplate().then(
                        (ok) => ok && setCard("manual"),
                      )
              }
              canSave={pending !== null}
              saving={savingPending || capture.phase === "saving"}
              onSave={() => {
                setSavingPending(true);
                void capture.save().finally(() => setSavingPending(false));
              }}
            />
            {measure ? (
              <section
                aria-label={t("History")}
                data-testid="measure-history"
                className="flex flex-col gap-2"
              >
                <h2 className="text-body font-semibold text-text">
                  {t("History")}
                </h2>
                <ul className="flex flex-col">
                  {complete.map((session) => (
                    <li key={session.id} className="border-b border-border">
                      <Pressable
                        type="button"
                        onClick={() =>
                          setViewId(
                            session.id === complete[0]?.id ? null : session.id,
                          )
                        }
                        aria-pressed={
                          (viewId ?? complete[0]?.id) === session.id
                        }
                        className="flex min-h-[46px] w-full cursor-pointer flex-col items-start gap-0.5 px-1 py-2 text-start transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none"
                      >
                        <span className="text-body text-text">
                          {new Date(session.created_at).toLocaleDateString(
                            undefined,
                            { year: "numeric", month: "short", day: "numeric" },
                          )}
                        </span>
                        <span className="text-caption text-text-2">
                          {sessionSummary(session, units.system)}
                        </span>
                      </Pressable>
                    </li>
                  ))}
                </ul>
              </section>
            ) : null}
          </div>
        </div>
      </PageBody>
      {dialogs}
    </AppPage>
  );
}
