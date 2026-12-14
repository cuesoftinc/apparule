"use client";

// Sketch to 3D (R4): a designer sketches on the pad or uploads a sketch, it is
// made into a 3D garment, and a ready one is previewed on the Try On stage and
// attached to a post so shoppers can try it on. Draw, then Submit; the list
// of the designer's sketches reads its status until each is ready.
import { ButtonLink } from "@/components/ui/Button";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { useRef, useState } from "react";
import { blobSrc } from "@/lib/blob-url";
import clsx from "clsx";
import { Undo2 } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { useSafetyCheckLine } from "@/controllers/use-safety-check-line";
import { useSketches } from "@/controllers/use-sketches";
import { useOwnLooks } from "@/controllers/use-own-looks";
import { ApiError } from "@/lib/api";
import type { GarmentSketch } from "@/models";
import { postsRepo } from "@/models/repositories/posts-repo";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import { uploadProblem } from "@/models/repositories/upload";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import { ErrorState } from "@/components/ui/ErrorState";
import { SafetyStartingLine } from "@/components/ui/SafetyStartingLine";
import { Input } from "@/components/ui/Input";
import { Select } from "@/components/ui/Select";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import {
  AppPage,
  PageBody,
  PageHeader,
} from "@/components/dashboard/page-scaffold";
import { useToasts } from "@/components/dashboard/toast-context";
import { TryOnBodyStage } from "@/components/dashboard/try-on/TryOnBodyStage";
import { SketchCanvas } from "./SketchCanvas";
import {
  SKETCH_COLOURS,
  SKETCH_WIDTHS,
  strokesToPng,
  undoStroke,
  type Stroke,
} from "./sketch-model";
import { tNow, N_ } from "@/i18n/marker";

export const WEARERS = [
  { value: "female", label: N_("Woman") },
  { value: "male", label: N_("Man") },
];

export const STATUS_LABEL: Record<GarmentSketch["status"], string> = {
  queued: N_("In Line"),
  processing: N_("Making 3D"),
  ready: N_("Ready"),
  failed: N_("Failed"),
};

const THUMB = "aspect-[4/5] w-16 shrink-0 rounded-card object-cover";

/** The sketches list while it loads: the same rows, in the same places (R35). */
export function SketchListSkeleton() {
  return (
    <ul
      aria-busy="true"
      data-testid="sketch-list-loading"
      className="flex flex-col gap-3"
    >
      {[0, 1, 2].map((i) => (
        <li key={i} data-slot="sketch-row" className="flex items-center gap-3">
          <SkeletonBlock className={clsx(THUMB, "rounded-card")} />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <Skeleton kind="line" className="h-4 w-1/2" />
            <Skeleton kind="line" className="h-3 w-1/4" />
          </div>
        </li>
      ))}
    </ul>
  );
}

function SketchRow({
  sketch,
  selected,
  onPreview,
}: {
  sketch: GarmentSketch;
  selected: boolean;
  onPreview: () => void;
}) {
  return (
    <li
      data-slot="sketch-row"
      data-testid="sketch-row"
      className="flex items-center gap-3"
    >
      {sketch.preview_url ? (
        // eslint-disable-next-line @next/next/no-img-element -- the designer's own upload
        <img
          src={sketch.preview_url}
          alt=""
          width={64}
          height={80}
          loading="lazy"
          decoding="async"
          className={THUMB}
        />
      ) : (
        <span className={clsx(THUMB, "bg-border")} aria-hidden />
      )}
      <div className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-body font-semibold text-text">
          {sketch.title}
        </span>
        <span
          data-testid="sketch-status"
          className={clsx(
            "text-micro",
            sketch.status === "failed" ? "text-error" : "text-text-2",
          )}
        >
          {STATUS_LABEL[sketch.status]}
        </span>
      </div>
      {sketch.status === "ready" && sketch.glb_url ? (
        <Button
          kind={selected ? "secondary" : "secondary"}
          size="sm"
          aria-pressed={selected}
          onClick={onPreview}
        >
          {tNow("Preview 3D")}
        </Button>
      ) : null}
    </li>
  );
}

function SketchPreview({ sketch }: { sketch: GarmentSketch }) {
  const { account } = useAuth();
  const { showToast } = useToasts();
  const looks = useOwnLooks(account?.username ?? null, true);
  const [postId, setPostId] = useState<string | undefined>();
  const [attaching, setAttaching] = useState(false);
  const options =
    looks.state.status === "ready"
      ? looks.state.looks.map((l) => ({ value: l.postId, label: l.title }))
      : [];

  const attach = async () => {
    if (!postId) return;
    setAttaching(true);
    try {
      await tryOnRepo.attachSketch(postId, sketch.id);
      showToast({
        kind: "success",
        message: N_("Attached. Try On is on for that post"),
      });
    } catch (e) {
      showToast({
        kind: "error",
        message:
          e instanceof ApiError
            ? e.message
            : tNow("Couldn't attach the sketch"),
      });
    } finally {
      setAttaching(false);
    }
  };

  return (
    <section
      aria-label={tNow("3D preview")}
      data-testid="sketch-preview"
      className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_380px] lg:items-start"
    >
      <TryOnBodyStage
        glbUrl={sketch.glb_url!}
        garment={{
          colour: null,
          roughness: 0.8,
          sheen: 0.2,
          sheenRoughness: 0.7,
          normalScale: 1,
        }}
        fallbackSrc={sketch.preview_url ?? undefined}
      />
      <div className="flex flex-col gap-3 px-page md:px-0">
        <h2 className="font-display text-title font-bold text-text">
          {sketch.title}
        </h2>
        <p className="text-body text-text-2">
          {tNow(
            "Attach this garment to one of your posts so shoppers can try it on.",
          )}
        </p>
        <Select
          aria-label={tNow("Post to attach to")}
          placeholder={
            looks.state.status === "loading"
              ? tNow("Loading your posts")
              : options.length === 0
                ? tNow("You have no posts yet")
                : tNow("Choose a post")
          }
          options={options}
          value={postId}
          onValueChange={setPostId}
          disabled={options.length === 0}
        />
        <Button
          disabled={!postId}
          loading={attaching}
          onClick={() => void attach()}
        >
          {tNow("Attach to a Post")}
        </Button>
      </div>
    </section>
  );
}

export function SketchStudioView() {
  const { account } = useAuth();
  const { showToast } = useToasts();
  const designer = account?.designer.enabled === true;
  const sketches = useSketches(designer);

  const [strokes, setStrokes] = useState<Stroke[]>([]);
  const [colour, setColour] = useState<string>(SKETCH_COLOURS[0]);
  const [widthId, setWidthId] = useState<string>(SKETCH_WIDTHS[1].id);
  const [upload, setUpload] = useState<{ file: File; url: string } | null>(
    null,
  );
  const [title, setTitle] = useState("");
  const [wearer, setWearer] = useState<string | undefined>();
  const [submitting, setSubmitting] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);
  const safety = useSafetyCheckLine();
  const [previewId, setPreviewId] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);

  const width = SKETCH_WIDTHS.find((w) => w.id === widthId)!.px;
  const hasArt = upload !== null || strokes.length > 0;
  const canSubmit = hasArt && title.trim().length > 0 && !submitting;
  const ready =
    sketches.state.status === "ready" ? sketches.state.sketches : [];
  const previewing = ready.find(
    (s) => s.id === previewId && s.status === "ready",
  );

  const chooseFile = (file: File | undefined) => {
    if (!file) return;
    if (upload) URL.revokeObjectURL(upload.url);
    setUpload({ file, url: URL.createObjectURL(file) });
  };
  const dropUpload = () => {
    if (upload) URL.revokeObjectURL(upload.url);
    setUpload(null);
  };

  const submit = async () => {
    setSubmitting(true);
    setFailure(null);
    safety.clear();
    let step: "upload" | "create" = "upload";
    try {
      const file = upload?.file ?? (await strokesToPng(strokes));
      const stored = await postsRepo.uploadMedia(file, {
        kind: "sketch",
        onSafetyCheckStarting: safety.onStarting,
        onChecking: safety.clear,
      });
      step = "create";
      await tryOnRepo.createSketch({
        image_key: stored.id,
        title: title.trim(),
        ...(wearer ? { wearer_hint: wearer } : {}),
      });
      showToast({
        kind: "success",
        message: N_("Sketch sent. We're making it 3D"),
      });
      setStrokes([]);
      dropUpload();
      setTitle("");
      sketches.reload();
    } catch (e) {
      setFailure(
        step === "upload"
          ? uploadProblem(e)
          : e instanceof ApiError
            ? e.message
            : tNow("Couldn't send the sketch"),
      );
    } finally {
      setSubmitting(false);
      safety.clear();
    }
  };

  if (!designer) {
    return (
      <AppPage>
        <PageHeader title={tNow("Sketch to 3D")} />
        <PageBody>
          <div
            role="status"
            data-testid="studio-designers-only"
            className="mx-auto flex max-w-sm flex-col items-center gap-3 py-16 text-center"
          >
            <h2 className="font-display text-body-lg font-bold text-text">
              {tNow("Sketch to 3D Is for Designers")}
            </h2>
            <p className="text-body text-text-2">
              {tNow(
                "Become a designer to turn your sketches into 3D garments that shoppers can try on.",
              )}
            </p>
            <ButtonLink
              kind="primary"
              size="md"
              href="/dashboard/designer/onboarding"
              className="focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
            >
              {tNow("Become a Designer")}
            </ButtonLink>
          </div>
        </PageBody>
      </AppPage>
    );
  }

  return (
    <AppPage>
      <PageHeader title={tNow("Sketch to 3D")} />
      <PageBody className="gap-10">
        {/* Tools, pad, then the form on a phone and a tablet (the pad is the
            phone's full width, a tablet's as tall as leaves the form in
            view); from 1024 the pad sits centred in the room left of a 380 px
            column, as tall as the screen leaves room for, with the tools and
            the form stacked beside it, so every control is in view. */}
        <div className="grid grid-cols-1 gap-4 md:gap-6 lg:grid-cols-[minmax(0,1fr)_380px] lg:grid-rows-[auto_1fr] lg:gap-x-10 lg:gap-y-6">
          <div
            data-testid="sketch-tools"
            className="flex min-w-0 flex-col gap-3 px-page pt-3 md:px-0 md:pt-0 lg:col-start-2 lg:row-start-1"
          >
            <div
              role="radiogroup"
              aria-label={tNow("Ink colour")}
              className="flex items-center justify-between gap-2 md:justify-start md:gap-4 lg:justify-between lg:gap-2"
            >
              {SKETCH_COLOURS.map((c) => (
                <Pressable
                  key={c}
                  type="button"
                  role="radio"
                  aria-checked={colour === c}
                  aria-label={tNow("Ink {c}", { c: c })}
                  disabled={upload !== null}
                  onClick={() => setColour(c)}
                  style={{ backgroundColor: c }}
                  className={clsx(
                    "size-8 cursor-pointer rounded-pill border border-border transition-transform duration-120 ease-standard hover:scale-110 active:scale-95 disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none motion-reduce:hover:scale-100",
                    colour === c &&
                      "ring-2 ring-accent ring-offset-2 ring-offset-bg",
                  )}
                />
              ))}
            </div>
            <div className="flex items-center justify-between gap-3">
              <div
                className="flex items-center gap-2"
                role="group"
                aria-label={tNow("Line width")}
              >
                {SKETCH_WIDTHS.map((w) => (
                  <Chip
                    key={w.id}
                    label={w.label}
                    kind={widthId === w.id ? "selected" : "default"}
                    disabled={upload !== null}
                    className="cursor-pointer"
                    onClick={() => setWidthId(w.id)}
                  />
                ))}
              </div>
              <div className="flex items-center gap-2">
                <Button
                  kind="secondary"
                  size="sm"
                  disabled={strokes.length === 0 || upload !== null}
                  onClick={() => setStrokes(undoStroke)}
                >
                  <Undo2 size={16} aria-hidden />

                  {tNow("Undo")}
                </Button>
                <Button
                  kind="secondary"
                  size="sm"
                  disabled={!hasArt}
                  onClick={() => {
                    setStrokes([]);
                    dropUpload();
                  }}
                >
                  {tNow("Clear")}
                </Button>
              </div>
            </div>
          </div>

          <div className="mx-auto w-full min-w-0 md:w-[min(100%,max(20rem,calc((100dvh-27rem)*0.8)))] lg:col-start-1 lg:row-span-2 lg:row-start-1 lg:w-[min(100%,max(20rem,calc((100dvh-11rem)*0.8)))]">
            {upload ? (
              // eslint-disable-next-line @next/next/no-img-element -- local preview of the chosen file
              <img
                data-image-size="local"
                src={blobSrc(upload.url)}
                alt={tNow("Your uploaded sketch")}
                data-testid="sketch-upload-preview"
                className="block aspect-[4/5] w-full border-y border-border bg-white object-contain md:rounded-card md:border"
              />
            ) : (
              <SketchCanvas
                strokes={strokes}
                colour={colour}
                width={width}
                disabled={submitting}
                onStroke={(s) => setStrokes((all) => [...all, s])}
              />
            )}
          </div>

          <div className="flex min-w-0 flex-col gap-4 px-page md:px-0 lg:col-start-2 lg:row-start-2">
            <div className="flex flex-col gap-1">
              <span className="text-micro font-semibold text-text-2">
                {tNow("Title")}
              </span>
              <Input
                aria-label={tNow("Title")}
                placeholder={tNow("Name this garment")}
                maxLength={80}
                value={title}
                onChange={(e) => setTitle(e.target.value)}
              />
            </div>
            <div className="flex flex-col gap-1">
              <span className="text-micro font-semibold text-text-2">
                {tNow("Wearer")}
              </span>
              <Select
                aria-label={tNow("Wearer")}
                placeholder={tNow("Who wears it")}
                options={WEARERS}
                value={wearer}
                onValueChange={setWearer}
              />
            </div>
            <FileInput
              ref={fileInput}
              accept="image/png,image/jpeg,image/webp"
              hidden
              data-testid="sketch-file"
              onChange={(e) => {
                chooseFile(e.target.files?.[0]);
                e.target.value = "";
              }}
            />
            {failure ? (
              <p
                role="alert"
                data-testid="sketch-failure"
                className="text-caption text-error"
              >
                {failure}
              </p>
            ) : null}
            {safety.starting ? <SafetyStartingLine /> : null}
            <ButtonGroup fill>
              <Button
                kind="secondary"
                disabled={submitting}
                onClick={() => fileInput.current?.click()}
              >
                {tNow("Upload Sketch")}
              </Button>
              <Button
                disabled={!canSubmit}
                loading={submitting}
                onClick={() => void submit()}
              >
                {failure ? tNow("Try Again") : tNow("Submit")}
              </Button>
            </ButtonGroup>
          </div>
        </div>

        {previewing ? (
          <SketchPreview key={previewing.id} sketch={previewing} />
        ) : null}

        <section
          aria-label={tNow("Your sketches")}
          className="flex max-w-xl flex-col gap-4 px-page md:px-0"
        >
          <h2 className="font-display text-body-lg font-bold text-text">
            {tNow("Your Sketches")}
          </h2>
          {sketches.state.status === "loading" ? (
            <SketchListSkeleton />
          ) : sketches.state.status === "error" ? (
            <ErrorState
              title={tNow("Couldn't load your sketches")}
              onRetry={sketches.reload}
            />
          ) : ready.length === 0 ? (
            <p data-testid="sketches-empty" className="text-body text-text-2">
              {tNow("Your sketches appear here once you submit one.")}
            </p>
          ) : (
            <ul className="flex flex-col gap-3">
              {ready.map((s) => (
                <SketchRow
                  key={s.id}
                  sketch={s}
                  selected={s.id === previewId}
                  onPreview={() => setPreviewId(s.id)}
                />
              ))}
            </ul>
          )}
          {sketches.making ? (
            <p role="status" className="text-micro text-text-2">
              {tNow("Making your sketch 3D. This page updates by itself.")}
            </p>
          ) : null}
        </section>
      </PageBody>
    </AppPage>
  );
}
