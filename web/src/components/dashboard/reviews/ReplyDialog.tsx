"use client";

// ReplyDialog — the designer's one reply to a review.
import { useState } from "react";
import type { Review } from "@/models";
import { REVIEW_MAX_CHARS } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";

export function ReplyDialog({
  review,
  onOpenChange,
  onSubmit,
}: {
  review: Review | null;
  onOpenChange: (open: boolean) => void;
  onSubmit: (review: Review, body: string) => Promise<void>;
}) {
  const [body, setBody] = useState("");
  const [busy, setBusy] = useState(false);
  const text = body.trim();
  return (
    <Sheet
      open={review !== null}
      onOpenChange={(open) => {
        if (!open) setBody("");
        onOpenChange(open);
      }}
      title="Reply to Review"
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!review || !text) return;
          setBusy(true);
          onSubmit(review, text).finally(() => {
            setBusy(false);
            setBody("");
          });
        }}
      >
        <p className="text-body text-text-2">
          You can reply once, and it shows under the review.
        </p>
        <Input
          kind="textarea"
          aria-label="Your reply"
          placeholder="Thank them or answer what they said"
          maxLength={REVIEW_MAX_CHARS}
          value={body}
          onChange={(e) => setBody(e.target.value)}
        />
        <footer className="flex gap-2">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            Cancel
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            disabled={!text}
            loading={busy}
          >
            Send Reply
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}
