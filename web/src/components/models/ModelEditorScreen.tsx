"use client";

// The signed-in model's own portfolio editor (R24): headline, bio, height,
// sizes, city, whether bookings are open, and the portfolio list with Add and
// Remove. A model-role switch off sends the account to Settings to turn it on.
import { Pressable } from "@/components/ui/Pressable";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { CalendarDays, Camera, Plus } from "@/components/icons";
import { labelYmd, ymd } from "@/components/ads/calendar-days";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { useToasts } from "@/components/dashboard/toast-context";
import { TextAreaField, TextField } from "@/components/ui/FormFields";
import { EventDateDialog } from "@/components/live/EventDateDialog";
import { MediaDropzone } from "@/components/ui/MediaDropzone";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Select } from "@/components/ui/Select";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { Switch } from "@/components/ui/Switch";
import { useMyModelProfile } from "@/controllers/use-models";
import { useSafetyCheckLine } from "@/controllers/use-safety-check-line";
import { SafetyStartingLine } from "@/components/ui/SafetyStartingLine";
import { modelsRepo } from "@/models/repositories/models-repo";
import { uploadProblem } from "@/models/repositories/upload";
import type {
  ModelProfileWrite,
  ModelSizes,
  MyModelProfile,
  PortfolioKind,
  PortfolioWrite,
} from "@/models/entities/modelling";
import {
  MODEL_GRID,
  PortfolioGridSkeleton,
  PortfolioTile,
} from "./model-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

interface Draft {
  headline: string;
  bio: string;
  height: string;
  bust: string;
  waist: string;
  hip: string;
  shoe: string;
  dress: string;
  city: string;
  bookable: boolean;
  rate_note: string;
}

const text = (n: number | null | undefined) => (n == null ? "" : String(n));
const num = (value: string): number | null => {
  const parsed = Number(value.replace(/[^\d.]/g, ""));
  return value.trim() === "" || !Number.isFinite(parsed) ? null : parsed;
};

export function draftOf(p: MyModelProfile): Draft {
  return {
    headline: p.headline,
    bio: p.bio,
    height: text(p.height_cm),
    bust: text(p.sizes.bust_cm),
    waist: text(p.sizes.waist_cm),
    hip: text(p.sizes.hip_cm),
    shoe: text(p.sizes.shoe_eu),
    dress: p.sizes.dress ?? "",
    city: p.city ?? "",
    bookable: p.bookable,
    rate_note: p.rate_note,
  };
}

export function writeOf(d: Draft): ModelProfileWrite {
  const sizes: ModelSizes = {
    bust_cm: num(d.bust),
    waist_cm: num(d.waist),
    hip_cm: num(d.hip),
    shoe_eu: num(d.shoe),
    dress: d.dress.trim() || null,
  };
  return {
    headline: d.headline.trim(),
    bio: d.bio.trim(),
    height_cm: num(d.height),
    sizes,
    city: d.city.trim() || null,
    bookable: d.bookable,
    rate_note: d.rate_note.trim(),
  };
}

/** The editor's loading drawing: the form's lines, then the portfolio grid. */
export function ModelEditorSkeleton() {
  return (
    <div
      data-testid="model-editor-skeleton"
      aria-hidden
      className="flex flex-col gap-8"
    >
      <div className="grid gap-4 md:max-w-[560px]">
        {[0, 1, 2, 3, 4].map((i) => (
          <SkeletonBlock key={i} className="h-[52px] w-full rounded-card" />
        ))}
      </div>
      <PortfolioGridSkeleton />
    </div>
  );
}

function AddItemDialog({
  open,
  onOpenChange,
  onAdd,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onAdd: (item: PortfolioWrite) => Promise<boolean>;
}) {
  const t = useT();
  const today = ymd(new Date());
  const [kind, setKind] = useState<PortfolioKind>("walk");
  const [title, setTitle] = useState("");
  const [day, setDay] = useState(today);
  const [picking, setPicking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [picture, setPicture] = useState<{
    id: string;
    url: string;
    name: string;
  } | null>(null);
  const [progress, setProgress] = useState<number | null>(null);
  const [uploadError, setUploadError] = useState<string | null>(null);
  const safety = useSafetyCheckLine();
  async function pick(files: File[]) {
    const file = files[0];
    if (!file) return;
    setUploadError(null);
    setProgress(0);
    try {
      const done = await modelsRepo.uploadPicture(
        file,
        setProgress,
        safety.onStarting,
      );
      setPicture({ ...done, name: file.name });
    } catch (error) {
      setUploadError(uploadProblem(error));
    } finally {
      setProgress(null);
      safety.clear();
    }
  }
  const [wasOpen, setWasOpen] = useState(open);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) {
      setPicture(null);
      setUploadError(null);
      setKind("walk");
      setTitle("");
      setDay(ymd(new Date()));
    }
  }
  return (
    <>
      <Sheet
        open={open}
        onOpenChange={onOpenChange}
        title={t("Add to Portfolio")}
        centered
        size="narrow"
      >
        <form
          className="flex flex-col gap-4"
          data-testid="portfolio-dialog"
          onSubmit={async (event) => {
            event.preventDefault();
            setBusy(true);
            const done = await onAdd({
              kind,
              title: title.trim(),
              occurred_on: day,
              media_id: picture?.id ?? null,
              media_url: picture?.url ?? null,
            });
            setBusy(false);
            if (done) onOpenChange(false);
          }}
        >
          <div className="flex flex-col gap-1">
            <span className="text-micro font-semibold text-text">
              {t("Type")}
            </span>
            <Select
              aria-label={t("Type")}
              value={kind}
              onValueChange={(v) => setKind(v as PortfolioKind)}
              options={[
                { value: "walk", label: N_("Walk") },
                { value: "shoot", label: N_("Shoot") },
              ]}
            />
          </div>
          <MediaDropzone
            state={
              progress !== null ? "uploading" : uploadError ? "error" : "empty"
            }
            progress={progress ?? 0}
            errorMessage={uploadError ?? undefined}
            errorHint={t("JPEG, PNG or WebP, 10 MB at most")}
            fileLabel={picture?.name}
            onFiles={(files) => void pick(files.slice(0, 1))}
          />
          {safety.starting ? <SafetyStartingLine /> : null}
          {picture ? (
            <p
              data-testid="portfolio-picture"
              className="text-micro text-text-2"
            >
              {t("Picture added:")} {picture.name}
            </p>
          ) : null}
          <TextField
            label={t("Title")}
            value={title}
            maxLength={80}
            onChange={(event) => setTitle(event.target.value)}
          />
          <div className="flex flex-col gap-1">
            <span className="text-micro font-semibold text-text">
              {t("Date")}
            </span>
            <Pressable
              type="button"
              onClick={() => setPicking(true)}
              className="flex h-11 w-full cursor-pointer items-center gap-2 rounded-card border border-border bg-bg-elev px-3 text-start text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
            >
              <CalendarDays size={18} className="text-text-2" aria-hidden />
              {labelYmd(day)}
            </Pressable>
          </div>
          <Button type="submit" loading={busy} disabled={title.trim() === ""}>
            {t("Add")}
          </Button>
        </form>
      </Sheet>
      <EventDateDialog
        open={picking}
        onOpenChange={setPicking}
        value={day}
        today="1990-01-01"
        onApply={setDay}
      />
    </>
  );
}

export function ModelEditorScreen() {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const editor = useMyModelProfile();
  const { state } = editor;
  const [edited, setDraft] = useState<Draft | null>(null);
  const draft =
    edited ?? (state.status === "ready" ? draftOf(state.data) : null);
  const [adding, setAdding] = useState(false);

  const back = {
    label: N_("Back to Models"),
    onBack: () => router.push("/dashboard/models"),
  };
  const set = (patch: Partial<Draft>) =>
    setDraft((d) => {
      const base = d ?? draft;
      return base ? { ...base, ...patch } : base;
    });

  if (state.status === "denied" || state.status === "error") {
    const needsRole = state.status === "denied";
    return (
      <AppPage>
        <PageHeader title={t("My Portfolio")} back={back} />
        <PageState>
          <div
            data-testid="model-editor"
            data-state={needsRole ? "no-role" : "error"}
          >
            {needsRole ? (
              <EmptyState
                context="profile"
                icon={Camera}
                title={t("Turn on the model role")}
                line={t("Switch it on in Settings to build a portfolio.")}
                ctaLabel={t("Open Roles")}
                onCta={() => router.push("/dashboard/settings/roles")}
              />
            ) : (
              <ErrorState
                title={t("Couldn't load your portfolio")}
                onRetry={editor.reload}
                master
              />
            )}
          </div>
        </PageState>
      </AppPage>
    );
  }

  if (state.status === "loading" || !draft) {
    return (
      <AppPage>
        <PageHeader title={t("My Portfolio")} back={back} />
        <PageBody>
          <ModelEditorSkeleton />
        </PageBody>
      </AppPage>
    );
  }

  const field = editor.failure?.field;
  return (
    <AppPage>
      <PageHeader title={t("My Portfolio")} back={back} />
      <PageBody>
        <div
          data-testid="model-editor"
          data-state="ready"
          className="flex flex-col gap-8 px-page pb-8 md:px-0"
        >
          <form
            className="flex flex-col gap-3 md:max-w-[560px]"
            onSubmit={async (event) => {
              event.preventDefault();
              if (await editor.save(writeOf(draft))) {
                showToast({ kind: "success", message: N_("Portfolio saved") });
              }
            }}
          >
            {editor.failure ? (
              <Banner tone="warn">{editor.failure.message}</Banner>
            ) : null}
            <TextField
              label={t("Headline")}
              value={draft.headline}
              maxLength={80}
              error={field === "headline" ? editor.failure?.message : null}
              onChange={(event) => set({ headline: event.target.value })}
            />
            <TextAreaField
              label={t("Bio")}
              value={draft.bio}
              maxLength={500}
              onChange={(event) => set({ bio: event.target.value })}
            />
            <TextField
              label={t("Height")}
              suffix="cm"
              inputMode="numeric"
              value={draft.height}
              error={field === "height_cm" ? editor.failure?.message : null}
              onChange={(event) => set({ height: event.target.value })}
            />
            <div className="grid grid-cols-2 gap-4">
              <TextField
                label={t("Bust")}
                suffix="cm"
                inputMode="numeric"
                value={draft.bust}
                onChange={(e) => set({ bust: e.target.value })}
              />
              <TextField
                label={t("Waist")}
                suffix="cm"
                inputMode="numeric"
                value={draft.waist}
                onChange={(e) => set({ waist: e.target.value })}
              />
              <TextField
                label={t("Hip")}
                suffix="cm"
                inputMode="numeric"
                value={draft.hip}
                onChange={(e) => set({ hip: e.target.value })}
              />
              <TextField
                label={t("Shoe (EU)")}
                inputMode="numeric"
                value={draft.shoe}
                onChange={(e) => set({ shoe: e.target.value })}
              />
              <TextField
                label={t("Dress")}
                value={draft.dress}
                maxLength={8}
                onChange={(e) => set({ dress: e.target.value })}
              />
              <TextField
                label={t("City")}
                value={draft.city}
                onChange={(e) => set({ city: e.target.value })}
              />
            </div>
            <TextField
              label={t("Rate Note")}
              value={draft.rate_note}
              maxLength={120}
              helper={t(
                "Shown on your profile. Offers go through a booking request.",
              )}
              onChange={(event) => set({ rate_note: event.target.value })}
            />
            <div className="flex h-14 items-center gap-3.5">
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="text-body text-text">
                  {t("Open for Bookings")}
                </span>
                <span className="text-micro text-text-2">
                  {t("Designers and organisers can send you requests")}
                </span>
              </div>
              <Switch
                aria-label={t("Open for Bookings")}
                checked={draft.bookable}
                onCheckedChange={(bookable) => set({ bookable })}
              />
            </div>
            <Button
              type="submit"
              loading={editor.busy}
              className="md:w-[200px]"
            >
              {t("Save")}
            </Button>
          </form>

          <section aria-label={t("Portfolio")} className="flex flex-col gap-3">
            <div className="flex min-h-10 items-center gap-3">
              <h2 className="min-w-0 flex-1 truncate font-display text-title font-semibold text-text">
                {t("Portfolio")}
              </h2>
              <Button
                kind="secondary"
                size="sm"
                onClick={() => setAdding(true)}
                data-testid="portfolio-add"
              >
                <Plus size={16} aria-hidden className="me-1" />

                {t("Add")}
              </Button>
            </div>
            {state.data.portfolio.length === 0 ? (
              <EmptyState
                context="profile"
                icon={Camera}
                title={t("No portfolio yet")}
                line={t("Add your walks and shoots.")}
              />
            ) : (
              <ul className={MODEL_GRID}>
                {state.data.portfolio.map((item) => (
                  <li key={item.id}>
                    <PortfolioTile
                      item={item}
                      onRemove={() => void editor.removeItem(item)}
                    />
                  </li>
                ))}
              </ul>
            )}
          </section>
        </div>
      </PageBody>
      <AddItemDialog
        open={adding}
        onOpenChange={setAdding}
        onAdd={editor.addItem}
      />
    </AppPage>
  );
}
