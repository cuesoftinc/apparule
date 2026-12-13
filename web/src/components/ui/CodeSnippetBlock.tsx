"use client";

// CodeSnippetBlock — design.md §8.2b Home section kit: `docker compose up`
// snippet with copy button → ✓ morph (pages.md A7/A7c; shared asset).
import { Button } from "./Button";
import { useState } from "react";
import clsx from "clsx";
import { Check, Copy } from "@/components/icons";
import { copyText } from "@/lib/copy-text";
import { useT } from "@/i18n/I18nProvider";

export interface CodeSnippetBlockProps {
  code?: string;
  className?: string;
}

export function CodeSnippetBlock({
  code = "docker compose up -d",
  className,
}: CodeSnippetBlockProps) {
  const t = useT();
  const [copied, setCopied] = useState(false);

  async function copy() {
    try {
      await copyText(code);
    } catch {
      // clipboard unavailable — morph anyway so the action never feels dead
    }
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  }

  return (
    <div
      className={clsx(
        "flex items-center gap-3 rounded-card border border-border bg-text/95 px-4 py-3",
        className,
      )}
    >
      <code className="flex-1 overflow-x-auto whitespace-nowrap font-mono text-body text-bg">
        <span className="select-none text-bg/50">$ </span>
        {code}
      </code>
      {/* Figma master (Stage 5): labeled Copy pill; ✓ Copied turns success */}
      <Button
        kind="secondary"
        size="sm"
        type="button"
        aria-label={copied ? t("Copied") : t("Copy command")}
        onClick={copy}
        className="shrink-0 gap-1.5"
      >
        {copied ? (
          <Check
            size={14}
            data-testid="copied-check"
            className="text-success"
          />
        ) : (
          <Copy size={14} />
        )}
        <span className={copied ? "text-success" : undefined}>
          {copied ? t("Copied") : t("Copy")}
        </span>
      </Button>
    </div>
  );
}
