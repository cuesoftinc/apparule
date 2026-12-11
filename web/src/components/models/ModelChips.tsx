"use client";

// Tagged models on a post card or its detail: one chip per model linking to
// the portfolio. A tagged model sees Remove My Tag beside them.
import { Button } from "@/components/ui/Button";
import { useState } from "react";
import { modelTagsRepo } from "@/models/repositories/models-repo";
import type { Post } from "@/models/entities/post";
import { ModelChipLink } from "./model-parts";
import { useT } from "@/i18n/I18nProvider";

export function ModelChips({
  models,
  postId,
  viewerUsername,
  onRemoved,
  className = "px-page",
}: {
  models: Post["model_tags"];
  postId?: string;
  viewerUsername?: string | null;
  onRemoved?: (username: string) => void;
  className?: string;
}) {
  const t = useT();
  const [gone, setGone] = useState<string[]>([]);
  const [failed, setFailed] = useState(false);
  const shown = (models ?? []).filter((m) => !gone.includes(m.username));
  if (shown.length === 0) return null;
  const mine = viewerUsername
    ? shown.some((m) => m.username === viewerUsername)
    : false;
  return (
    <div
      data-testid="model-chips"
      className={`flex flex-wrap items-center gap-2 ${className}`}
    >
      <span className="text-micro text-text-2">{t("Models")}</span>
      {shown.map((m) => (
        <ModelChipLink
          key={m.username}
          username={m.username}
          name={m.display_name}
          avatarUrl={m.avatar_url}
        />
      ))}
      {mine && postId ? (
        <Button
          kind="secondary"
          size="sm"
          type="button"
          data-testid="remove-my-tag"
          onClick={async () => {
            setFailed(false);
            try {
              await modelTagsRepo.removeMine(postId);
              setGone((g) => [...g, viewerUsername!]);
              onRemoved?.(viewerUsername!);
            } catch {
              setFailed(true);
            }
          }}
          className="focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
        >
          {t("Remove My Tag")}
        </Button>
      ) : null}
      {failed ? (
        <span role="alert" className="text-micro text-error">
          {t("Couldn't remove your tag")}
        </span>
      ) : null}
    </div>
  );
}
