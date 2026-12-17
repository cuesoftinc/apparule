"use client";

// The author's Edit Post: caption, price and turnaround change after publishing.
import { useState } from "react";
import type { Post } from "@/models";
import { announcePostEdited } from "@/controllers/post-events";
import { CAPTION_MAX, parseGarmentLength } from "@/controllers/use-composer";
import { postsRepo } from "@/models/repositories/posts-repo";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { TextAreaField, TextField } from "@/components/ui/FormFields";
import { currencySymbol, inputToMinor, minorToInput } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { useToasts } from "../toast-context";

function Form({
  post,
  onDone,
}: {
  post: Post;
  onDone: (saved: boolean) => void;
}) {
  const t = useT();
  const { showToast } = useToasts();
  const [caption, setCaption] = useState(post.caption);
  const [price, setPrice] = useState(
    minorToInput(post.base_price_cents, post.currency),
  );
  const [days, setDays] = useState(String(post.turnaround_days));
  const [length, setLength] = useState(
    post.garment_length_cm == null ? "" : String(post.garment_length_cm),
  );
  const [busy, setBusy] = useState(false);
  const priced = post.base_price_cents !== null && post.currency !== "";
  const minor = inputToMinor(price, post.currency);
  const turnaround = Number(days);
  const lengthCm = parseGarmentLength(length);
  const lengthChanged = lengthCm !== (post.garment_length_cm ?? null);
  const valid =
    !Number.isNaN(lengthCm) &&
    caption.trim() !== "" &&
    turnaround >= 1 &&
    turnaround <= 365 &&
    (!priced || (price !== "" && minor !== null && minor > 0));

  const save = async () => {
    if (!valid || busy) return;
    setBusy(true);
    try {
      const saved = await postsRepo.update(post.id, {
        caption: caption.trim(),
        turnaround_days: turnaround,
        ...(lengthChanged
          ? lengthCm === null
            ? { clear_garment_length: true }
            : { garment_length_cm: lengthCm }
          : {}),
        ...(priced && minor !== null
          ? { price: { amount_minor: minor, currency: post.currency } }
          : {}),
      });
      announcePostEdited(saved);
      showToast({ kind: "success", message: N_("Post updated") });
      onDone(true);
    } catch {
      showToast({ kind: "error", message: N_("Couldn't update the post") });
      setBusy(false);
    }
  };

  return (
    <div className="flex flex-col gap-4">
      <TextAreaField
        label={t("Caption")}
        value={caption}
        maxLength={CAPTION_MAX}
        onChange={(event) => setCaption(event.target.value)}
        aria-required
      />
      {post.front_photo_wanted ? (
        <p role="status" className="text-micro text-text-2">
          {t(
            "Your photos show only the back of the garment, so Try On is off. Post it again with a photo of the front.",
          )}
        </p>
      ) : null}
      {priced ? (
        <TextField
          label={t("Base Price")}
          prefix={currencySymbol(post.currency)}
          inputMode="decimal"
          value={price}
          onChange={(event) => setPrice(event.target.value)}
        />
      ) : null}
      <TextField
        label={t("Turnaround")}
        suffix="days"
        inputMode="numeric"
        value={days}
        maxLength={3}
        onChange={(event) => setDays(event.target.value.replace(/\D/g, ""))}
      />
      <TextField
        label={t("Garment length (cm)")}
        suffix="cm"
        inputMode="decimal"
        value={length}
        maxLength={5}
        helper={
          post.garment_length_wanted
            ? t(
                "Your photo cuts off the hem. Add the garment length so its 3D garment is the right length.",
              )
            : t("Optional. From the highest point to the hem.")
        }
        onChange={(event) =>
          setLength(event.target.value.replace(/[^\d.,]/g, ""))
        }
      />
      <footer className="flex gap-2">
        <Button
          kind="secondary"
          className="flex-1"
          onClick={() => onDone(false)}
        >
          {t("Cancel")}
        </Button>
        <Button
          className="flex-1"
          loading={busy}
          disabled={!valid}
          onClick={() => void save()}
        >
          {t("Save")}
        </Button>
      </footer>
    </div>
  );
}

export function EditPostDialog({
  post,
  onOpenChange,
}: {
  post: Post | null;
  onOpenChange: (open: boolean) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={post !== null}
      onOpenChange={onOpenChange}
      title={t("Edit Post")}
      centered
      size="narrow"
    >
      {post ? (
        <Form key={post.id} post={post} onDone={() => onOpenChange(false)} />
      ) : null}
    </Sheet>
  );
}
