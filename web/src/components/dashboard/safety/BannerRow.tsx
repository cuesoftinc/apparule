"use client";

// Banner Row with a title (Figma Web 12): a 24 px glyph, the title over one
// caption line and a hairline under it. Used by the report and block errors,
// Under Review and Messaging Restricted.
import clsx from "clsx";
import { CircleAlert } from "lucide-react";
import type { ReactNode } from "react";

export interface BannerRowProps {
  tone: "error" | "warn";
  title: string;
  children: ReactNode;
  testId?: string;
  className?: string;
}

export function BannerRow({
  tone,
  title,
  children,
  testId,
  className,
}: BannerRowProps) {
  return (
    <div
      role={tone === "error" ? "alert" : "status"}
      data-testid={testId}
      data-tone={tone}
      className={clsx(
        "flex items-center gap-3 border-b border-border px-4 py-3",
        className,
      )}
    >
      <CircleAlert
        size={24}
        strokeWidth={1.5}
        aria-hidden
        className={clsx(
          "shrink-0",
          tone === "error" ? "text-error" : "text-warn-text",
        )}
      />
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <p className="text-body font-semibold text-text">{title}</p>
        <p className="text-micro text-text-2">{children}</p>
      </div>
    </div>
  );
}
