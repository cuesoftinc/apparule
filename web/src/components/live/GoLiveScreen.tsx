"use client";

// Go Live · Setup (LV3, pages.md D-4): the camera preview, a title, the look
// pinned over the stream, comments on or off and Go Live. Designers aged 18
// and over only; the preview is the browser's camera, else the host's still.
import clsx from "clsx";
import { CircleAlert, MessageSquare, Radio, RefreshCw } from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { DialogField, LineInput } from "@/components/ads/AdsFields";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { Switch } from "@/components/ui/Switch";
import { useAuth } from "@/auth/AuthContext";
import { useCameraPreview } from "@/controllers/use-camera";
import { useGoLive, useOwnLooks } from "@/controllers/use-live";
import { formatMoney } from "@/lib/format";
import type { Post } from "@/models/entities/post";
import {
  CREATOR_FORM_GRID,
  CreatorPage,
} from "@/components/create/CreatorPage";
import { PageBody, PageState } from "@/components/dashboard/page-scaffold";
import { CameraVideo } from "./LiveRoom";

const STILL = "/landing/look-ankara-suit.w960.webp";

const lookTitle = (post: Post) =>
  post.caption.split("\n")[0].slice(0, 48) || "Untitled look";

const lookLabel = (post: Post) =>
  post.base_price_cents === null
    ? lookTitle(post)
    : `${lookTitle(post)} · ${formatMoney(post.base_price_cents, post.currency)}`;

function Preview() {
  const camera = useCameraPreview();
  return (
    <div
      data-testid="live-preview"
      data-camera={camera.status}
      className="relative mt-2 h-[200px] overflow-hidden rounded-2xl bg-raised md:mt-0 md:aspect-[2/1] md:h-auto min-[900px]:aspect-video"
    >
      <Image
        src={STILL}
        alt=""
        fill
        sizes="(min-width: 900px) 640px, 100vw"
        className="object-cover"
      />
      <CameraVideo
        stream={camera.media}
        className={clsx(
          "absolute inset-0 size-full object-cover",
          camera.status !== "on" && "hidden",
          camera.facing === "user" && "-scale-x-100",
        )}
      />
      <button
        type="button"
        aria-label="Flip camera"
        onClick={camera.flip}
        className="absolute bottom-3 right-3 grid size-9 cursor-pointer place-items-center rounded-pill bg-media-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/70 active:bg-scrim motion-reduce:transition-none"
      >
        <RefreshCw size={18} aria-hidden />
      </button>
    </div>
  );
}

function LookDialog({
  open,
  onOpenChange,
  looks,
  value,
  onSelect,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  looks: Post[];
  value: string | null;
  onSelect: (id: string | null) => void;
}) {
  const rows: { id: string | null; post?: Post }[] = [
    { id: null },
    ...looks.map((post) => ({ id: post.id, post })),
  ];
  return (
    <Sheet open={open} onOpenChange={onOpenChange} title="Pinned Look" centered>
      <ul role="radiogroup" aria-label="Pinned look" className="flex flex-col">
        {rows.map((row) => (
          <li key={row.id ?? "none"}>
            <button
              type="button"
              role="radio"
              aria-checked={row.id === value}
              onClick={() => {
                onSelect(row.id);
                onOpenChange(false);
              }}
              className="flex w-full cursor-pointer items-center gap-3 rounded-card px-2 py-2.5 text-left transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            >
              <span
                aria-hidden
                className={clsx(
                  "grid size-5 shrink-0 place-items-center rounded-pill border-2",
                  row.id === value ? "border-accent" : "border-line-strong",
                )}
              >
                {row.id === value ? (
                  <span className="size-2.5 rounded-pill bg-accent" />
                ) : null}
              </span>
              {row.post?.media[0] ? (
                <span className="relative size-10 shrink-0 overflow-hidden rounded-card bg-raised">
                  <Image
                    src={row.post.media[0].url}
                    alt=""
                    fill
                    sizes="40px"
                    className="object-cover"
                  />
                </span>
              ) : null}
              <span className="min-w-0 truncate text-body font-semibold text-text">
                {row.post ? lookLabel(row.post) : "None"}
              </span>
            </button>
          </li>
        ))}
      </ul>
    </Sheet>
  );
}

function FormSkeleton() {
  return (
    <div
      data-testid="go-live-skeleton"
      className={clsx("mt-2 md:mt-0", CREATOR_FORM_GRID)}
    >
      <Skeleton
        kind="media"
        className="h-[200px] rounded-2xl md:aspect-[2/1] md:h-auto min-[900px]:aspect-video"
      />
      <div>
        {[0, 1].map((i) => (
          <div key={i} aria-hidden className="mt-4 min-[900px]:first:mt-0">
            <SkeletonBlock className="h-2 w-[50px] rounded-pill" />
            <SkeletonBlock className="mt-3 h-6 rounded-card" />
          </div>
        ))}
        <Button kind="tonal" className="mt-6 w-full" disabled>
          Go Live
        </Button>
      </div>
    </div>
  );
}

export function GoLiveScreen() {
  const router = useRouter();
  const { account } = useAuth();
  const looks = useOwnLooks(account?.username ?? null);
  const { start, busy, failure, clear } = useGoLive();
  const [title, setTitle] = useState("");
  const [lookId, setLookId] = useState<string | null>(null);
  const [comments, setComments] = useState(true);
  const [missingTitle, setMissingTitle] = useState(false);
  const [picking, setPicking] = useState(false);

  const allowed =
    account?.designer.enabled === true && account.age_band !== "13_17";
  if (!allowed) {
    return (
      <CreatorPage
        testId="go-live"
        state="denied"
        title="Go Live"
        backHref="/dashboard/live"
        backLabel="Back to runways"
      >
        <PageState>
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind="denied"
            icon={Radio}
            title="Live is for designers"
            body="Designer accounts aged 18 and over can go live. You can still watch and comment."
            actionLabel="Browse Runways"
            actionHref="/dashboard/live"
          />
        </PageState>
      </CreatorPage>
    );
  }

  const posts = looks.state.status === "ready" ? looks.state.data : [];
  const picked = posts.find((p) => p.id === lookId);

  const submit = async () => {
    clear();
    if (title.trim() === "") {
      setMissingTitle(true);
      return;
    }
    const stream = await start({
      title,
      lookPostId: lookId,
      allowComments: comments,
    });
    if (stream) router.push(`/dashboard/live/go/${stream.id}`);
  };

  const problem =
    failure === "already_active"
      ? {
          title: "You already have a live stream",
          body: "End it before you start a new one.",
        }
      : failure === "denied"
        ? {
            title: "Live is for designers aged 18 and over",
            body: "Your account can't go live.",
          }
        : failure === "failed"
          ? {
              title: "Couldn't start the stream",
              body: "Check your connection and try again.",
            }
          : null;

  return (
    <CreatorPage
      testId="go-live"
      state={busy ? "starting" : "ready"}
      title="Go Live"
      backHref="/dashboard/live"
      backLabel="Back to runways"
    >
      <PageBody className="px-4 pb-10 md:px-0 md:pb-0">
        {busy ? (
          <FormSkeleton />
        ) : (
          <form
            className={CREATOR_FORM_GRID}
            noValidate
            onSubmit={(e) => {
              e.preventDefault();
              void submit();
            }}
          >
            {problem ? (
              <div
                role="alert"
                data-testid="go-live-problem"
                className="mb-2 flex items-center gap-3 border-b border-border px-3 pb-3 min-[900px]:col-span-2 min-[900px]:mb-6"
              >
                <CircleAlert
                  size={22}
                  className="shrink-0 text-error"
                  aria-hidden
                />
                <div>
                  <p className="text-body font-semibold text-text">
                    {problem.title}
                  </p>
                  <p className="text-caption text-text-2">{problem.body}</p>
                </div>
              </div>
            ) : null}
            <Preview />
            <div className="flex min-w-0 flex-col">
              <LineInput
                valueSize="md"
                className="mt-3 min-[900px]:mt-0"
                label="Title"
                value={title}
                maxLength={120}
                error={
                  missingTitle && title.trim() === "" ? "Add a title" : null
                }
                onChange={(e) => {
                  setTitle(e.target.value);
                  setMissingTitle(false);
                }}
              />
              <DialogField
                valueSize="md"
                className="mt-2"
                label="Pinned Look"
                value={picked ? lookLabel(picked) : "None"}
                onOpen={() => setPicking(true)}
              />
              <div className="mt-4 flex items-center gap-3 px-4 py-3">
                <MessageSquare
                  size={22}
                  className="shrink-0 text-text"
                  aria-hidden
                />
                <span className="flex-1 text-body text-text">
                  Allow comments
                </span>
                <Switch
                  aria-label="Allow comments"
                  checked={comments}
                  onCheckedChange={setComments}
                />
              </div>
              <p className="mt-1 px-1 text-caption text-text-2">
                Streams last up to 4 hours and end after 5 minutes with no
                signal.
              </p>
              <Button type="submit" className="mt-6 w-full">
                Go Live
              </Button>
            </div>
          </form>
        )}
      </PageBody>
      <LookDialog
        open={picking}
        onOpenChange={setPicking}
        looks={posts}
        value={lookId}
        onSelect={setLookId}
      />
    </CreatorPage>
  );
}
