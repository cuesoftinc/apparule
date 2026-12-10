"use client";

// A Try On state that is not the picture or the 3D stage: a plain message and
// one way on, in the stage's own frame so nothing shifts (no dead end).
import Link from "next/link";
import { Button } from "@/components/ui/Button";
import { TRY_ON_STAGE_HEIGHT, TryOnLayout } from "./TryOnLayout";
import { tNow } from "@/i18n/marker";

export interface TryOnNoticeAction {
  label: string;
  href?: string;
  onClick?: () => void;
}

export interface TryOnNoticeCardProps {
  title: string;
  body: string;
  action?: TryOnNoticeAction;
  /** The box's size; the 3D stage's by default, the picture's on the Photo tab. */
  boxClassName?: string;
  testId?: string;
}

export interface TryOnNoticeProps extends Omit<
  TryOnNoticeCardProps,
  "boxClassName" | "testId"
> {
  /** The post's own page: always offered, so the screen never strands. */
  postHref: string;
}

const ACTION_CLASS =
  "inline-flex h-11 cursor-pointer items-center justify-center whitespace-nowrap rounded-card bg-accent px-4 text-body font-bold text-on-accent transition-colors duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none";

export function TryOnNoticeCard({
  title,
  body,
  action,
  boxClassName = `${TRY_ON_STAGE_HEIGHT} w-full`,
  testId = "try-on-notice",
}: TryOnNoticeCardProps) {
  return (
    <div
      role="status"
      data-testid={testId}
      className={`${boxClassName} flex flex-col items-center justify-center gap-3 rounded-card border border-border bg-bg-elev px-6 text-center`}
    >
      <h2 className="font-display text-body-lg font-bold text-text">{title}</h2>
      <p className="max-w-sm text-body text-text-2">{body}</p>
      {action?.href ? (
        <Link href={action.href} className={ACTION_CLASS}>
          {action.label}
        </Link>
      ) : action ? (
        <Button onClick={action.onClick}>{action.label}</Button>
      ) : null}
    </div>
  );
}

export function TryOnNotice({ postHref, ...card }: TryOnNoticeProps) {
  return (
    <TryOnLayout
      stage={<TryOnNoticeCard {...card} />}
      controls={
        <Link
          href={postHref}
          className="inline-flex h-11 w-fit cursor-pointer items-center rounded-card px-3 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
        >
          {tNow("View Post")}
        </Link>
      }
    />
  );
}
