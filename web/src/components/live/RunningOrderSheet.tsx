"use client";

// The host's running order: the looks of a show in the order they walk, with
// move up, move down, remove and add. One sheet before the show (Go Live) and
// during it (the broadcast); the order is sent on Save.
import { useState } from "react";
import { ChevronDown, ChevronUp, Plus, Trash2 } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { IconButton } from "@/components/ui/IconButton";
import { Sheet } from "@/components/ui/Sheet";
import type { Post } from "@/models/entities/post";
import { useT } from "@/i18n/I18nProvider";

export interface OrderEntry {
  postId: string;
  caption: string;
  coverUrl: string | null;
}

export const entryOfPost = (post: Post): OrderEntry => ({
  postId: post.id,
  caption: post.caption.split("\n")[0].slice(0, 48),
  coverUrl: post.media[0]?.url ?? null,
});

const move = <T,>(list: T[], from: number, to: number): T[] => {
  const next = [...list];
  next.splice(to, 0, ...next.splice(from, 1));
  return next;
};

function Thumb({ url }: { url: string | null }) {
  return url ? (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={url}
      alt=""
      width={40}
      height={40}
      loading="lazy"
      decoding="async"
      className="size-10 shrink-0 rounded-card bg-raised object-cover"
    />
  ) : (
    <span aria-hidden className="size-10 shrink-0 rounded-card bg-raised" />
  );
}

export function RunningOrderSheet({
  open,
  onOpenChange,
  initial,
  candidates,
  onSave,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  /** The order now, first to last. */
  initial: OrderEntry[];
  /** Looks the host may add. */
  candidates: OrderEntry[];
  /** Resolves false when the order was not saved. */
  onSave: (postIds: string[]) => Promise<boolean>;
}) {
  const t = useT();
  const [order, setOrder] = useState(initial);
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);
  const chosen = new Set(order.map((e) => e.postId));
  const addable = candidates.filter((c) => !chosen.has(c.postId));
  const label = (e: OrderEntry) => e.caption || t("Untitled look");

  const save = async () => {
    setSaving(true);
    setFailed(false);
    const ok = await onSave(order.map((e) => e.postId));
    setSaving(false);
    if (ok) onOpenChange(false);
    else setFailed(true);
  };

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Running Order")}
      centered
    >
      {order.length === 0 ? (
        <p className="text-body text-text-2">
          {t("No looks in the order yet")}
        </p>
      ) : (
        <ol
          aria-label={t("Running Order")}
          data-testid="running-order"
          className="m-0 flex list-none flex-col p-0"
        >
          {order.map((entry, i) => (
            <li key={entry.postId} className="flex items-center gap-2 py-1.5">
              <Thumb url={entry.coverUrl} />
              <span className="min-w-0 flex-1 truncate text-body font-semibold text-text">
                {label(entry)}
              </span>
              <IconButton
                size="sm"
                tone="muted"
                aria-label={t("Move {look} up", { look: label(entry) })}
                disabled={i === 0}
                onClick={() => setOrder(move(order, i, i - 1))}
              >
                <ChevronUp size={20} aria-hidden />
              </IconButton>
              <IconButton
                size="sm"
                tone="muted"
                aria-label={t("Move {look} down", { look: label(entry) })}
                disabled={i === order.length - 1}
                onClick={() => setOrder(move(order, i, i + 1))}
              >
                <ChevronDown size={20} aria-hidden />
              </IconButton>
              <IconButton
                size="sm"
                tone="muted"
                aria-label={t("Remove {look}", { look: label(entry) })}
                onClick={() =>
                  setOrder(order.filter((e) => e.postId !== entry.postId))
                }
              >
                <Trash2 size={20} aria-hidden />
              </IconButton>
            </li>
          ))}
        </ol>
      )}
      {addable.length > 0 ? (
        <>
          <h3 className="mt-4 font-display text-body font-bold text-text">
            {t("Add a Look")}
          </h3>
          <ul className="m-0 flex list-none flex-col p-0">
            {addable.map((entry) => (
              <li key={entry.postId} className="flex items-center gap-2 py-1.5">
                <Thumb url={entry.coverUrl} />
                <span className="min-w-0 flex-1 truncate text-body text-text">
                  {label(entry)}
                </span>
                <IconButton
                  size="sm"
                  tone="muted"
                  aria-label={t("Add {look}", { look: label(entry) })}
                  onClick={() => setOrder([...order, entry])}
                >
                  <Plus size={20} aria-hidden />
                </IconButton>
              </li>
            ))}
          </ul>
        </>
      ) : null}
      {failed ? (
        <p role="alert" className="mt-3 text-caption text-error">
          {t("That didn’t work. Try again")}
        </p>
      ) : null}
      <Button
        className="mt-4 w-full"
        loading={saving}
        onClick={() => void save()}
      >
        {t("Save Order")}
      </Button>
    </Sheet>
  );
}
