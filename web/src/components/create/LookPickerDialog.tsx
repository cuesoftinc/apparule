"use client";

// Tag a Look: the dialog behind the shirt tool of a story and the Tagged Look
// field of a Reel. One radio row per priced look of the account, a row to
// clear the tag, a skeleton while the looks load and a retry when they fail.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check, Shirt } from "lucide-react";
import Image from "next/image";
import type { OwnLook, OwnLooksState } from "@/controllers/use-own-looks";
import { formatMoney } from "@/lib/format";
import { Skeleton } from "@/components/ui/Skeleton";
import { CreatorDialog } from "./CreatorDialog";
import { CreatorState } from "./CreatorState";
import { useT } from "@/i18n/I18nProvider";

function Row({
  selected,
  onClick,
  thumb,
  title,
  detail,
}: {
  selected: boolean;
  onClick: () => void;
  thumb: string | null;
  title: string;
  detail: string;
}) {
  return (
    <Pressable
      type="button"
      role="radio"
      aria-checked={selected}
      onClick={onClick}
      className={clsx(
        "flex h-16 w-full cursor-pointer items-center gap-3 rounded-card px-2 text-start transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "hover:bg-hover active:bg-pressed",
        selected && "bg-accent-tint",
      )}
    >
      <span className="relative grid h-12 w-10 shrink-0 place-items-center overflow-hidden rounded-[8px] bg-raised text-text-2">
        {thumb ? (
          <Image
            src={thumb}
            alt=""
            fill
            sizes="40px"
            className="object-cover"
          />
        ) : (
          <Shirt size={18} aria-hidden />
        )}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-body font-semibold text-text">
          {title}
        </span>
        <span className="tnum text-caption text-text-2">{detail}</span>
      </span>
      <span
        aria-hidden
        className={clsx(
          "grid size-6 shrink-0 place-items-center rounded-pill border",
          selected
            ? "border-transparent bg-accent text-on-accent"
            : "border-line-strong",
        )}
      >
        {selected ? <Check size={14} strokeWidth={3} /> : null}
      </span>
    </Pressable>
  );
}

export function LookPickerDialog({
  open,
  onOpenChange,
  looks,
  selectedId,
  onSelect,
  onRetry,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  looks: OwnLooksState;
  selectedId: string | null;
  onSelect: (look: OwnLook | null) => void;
  onRetry: () => void;
}) {
  const t = useT();
  return (
    <CreatorDialog
      open={open}
      onOpenChange={onOpenChange}
      title={t("Tag a Look")}
      testId="look-picker"
      raised
    >
      {looks.status === "loading" ? (
        <div aria-busy="true" className="flex flex-col gap-2 p-4">
          {[0, 1, 2].map((n) => (
            <Skeleton key={n} kind="line" className="h-16! rounded-card!" />
          ))}
        </div>
      ) : looks.status === "error" ? (
        <CreatorState
          kind="error"
          state="looks-error"
          title={t("Couldn’t load your looks")}
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={onRetry}
          primary
          className="py-12"
        />
      ) : looks.looks.length === 0 ? (
        <CreatorState
          kind="camera"
          state="looks-empty"
          title={t("No looks with a price yet")}
          body={t("Post an outfit with a base price to tag it here.")}
          actionLabel={t("Post an Outfit")}
          actionHref="/dashboard/create"
          onAction={() => onOpenChange(false)}
          className="py-12"
        />
      ) : (
        <div
          role="radiogroup"
          aria-label={t("Looks")}
          className="flex flex-col p-2"
        >
          <Row
            selected={selectedId === null}
            onClick={() => {
              onSelect(null);
              onOpenChange(false);
            }}
            thumb={null}
            title={t("No look")}
            detail={t("Leave the tag off")}
          />
          {looks.looks.map((look) => (
            <Row
              key={look.postId}
              selected={look.postId === selectedId}
              onClick={() => {
                onSelect(look);
                onOpenChange(false);
              }}
              thumb={look.thumbUrl}
              title={look.title}
              detail={
                look.priceMinor === null
                  ? t("Quote on request")
                  : formatMoney(look.priceMinor, look.currency)
              }
            />
          ))}
        </div>
      )}
    </CreatorDialog>
  );
}
