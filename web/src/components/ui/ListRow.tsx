"use client";

// ListRow — Figma UserRow 97:1248: a 12 px gap row, a leading avatar or icon,
// a 14 semibold title over a 12 meta line, and a trailing slot. The main
// part opens on press (onOpen) or the whole row is a link (href).
import Link from "next/link";
import { Pressable } from "./Pressable";
import clsx from "clsx";
import type { HTMLAttributes, ReactNode } from "react";

export interface ListRowProps extends Omit<
  HTMLAttributes<HTMLElement>,
  "title" | "children"
> {
  leading?: ReactNode;
  title: ReactNode;
  meta?: ReactNode;
  trailing?: ReactNode;
  /** The leading and text open on press; the trailing slot stays its own control. */
  onOpen?: () => void;
  /** The whole row is one link; the trailing slot is only a picture. */
  href?: string;
  as?: "li" | "div";
}

const BASE = "flex w-full items-center gap-3";

function Main({
  leading,
  title,
  meta,
}: Pick<ListRowProps, "leading" | "title" | "meta">) {
  return (
    <>
      {leading}
      <span className="min-w-0 flex-1">
        <span className="block truncate text-body font-semibold text-text">
          {title}
        </span>
        {meta ? (
          <span className="block truncate text-micro text-text-2">{meta}</span>
        ) : null}
      </span>
    </>
  );
}

export function ListRow({
  leading,
  title,
  meta,
  trailing,
  onOpen,
  href,
  as: As = "div",
  className,
  ...rest
}: ListRowProps) {
  if (href) {
    return (
      <Link
        href={href}
        className={clsx(
          BASE,
          "cursor-pointer text-start transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
          className,
        )}
        {...(rest as HTMLAttributes<HTMLAnchorElement>)}
      >
        <Main leading={leading} title={title} meta={meta} />
        {trailing}
      </Link>
    );
  }
  return (
    <As className={clsx(BASE, "py-2", className)} {...rest}>
      {onOpen ? (
        <Pressable
          type="button"
          onClick={onOpen}
          className="flex min-w-0 flex-1 items-center gap-3 text-start"
        >
          <Main leading={leading} title={title} meta={meta} />
        </Pressable>
      ) : (
        <Main leading={leading} title={title} meta={meta} />
      )}
      {trailing}
    </As>
  );
}
