import type { ComponentProps, ReactNode } from "react";
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";
import { CheckMark, Glyph } from "./landing-glyphs";
import { FOCUS, INK, MOTION, ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import type { PublicFact, PublicLink } from "./public-pages-content";
import { IconWrap, SectionHeader, type IconName } from "./parts";

// Wrapped text of the public pages never leaves one word alone on its last line.
export const PROSE = "text-pretty";

/** Binds a line's last two words, so its last line never holds one word where text-pretty still leaves one. */
export function unorphan(text: string): string {
  return text.replace(/\s+(\S+)\s*$/, "\u00a0$1");
}
/** A text of the public pages in the language picked, its last two words bound. */
function useSay() {
  const t = useT();
  return (text: string) => unorphan(t(text));
}

/** A text of the public pages in the language picked, its last two words bound. */
export function PublicText({ children }: { children: string }) {
  const say = useSay();
  return <>{say(children)}</>;
}

/**
 * The section header of a public page: its words in the language picked (the
 * title is split into words, so it cannot wait for the JSX runtime), and with
 * `prose` the subtitle's last two words bound.
 */
export function PublicHeader({
  eyebrow,
  title,
  subtitle,
  prose,
  ...rest
}: ComponentProps<typeof SectionHeader>) {
  const t = useT();
  return (
    <SectionHeader
      {...rest}
      prose={prose}
      eyebrow={eyebrow ? t(eyebrow) : undefined}
      title={t(title)}
      subtitle={
        subtitle ? (prose ? unorphan(t(subtitle)) : t(subtitle)) : undefined
      }
    />
  );
}

// A title is one or two short lines: balanced, its last line never holds one word, whatever the font metrics.
const TITLE = "text-balance";

const CARD =
  "flex min-w-0 flex-col items-start gap-3 rounded-2xl border border-ln-line bg-ln-surface p-6";

/** A titled card of the public pages: the Feature Card's icon, title and line, then its own content. */
export function InfoCard({
  icon,
  title,
  body,
  children,
  headingLevel: Heading = "h2",
  className,
}: {
  icon: IconName;
  title: string;
  body: string;
  children?: ReactNode;
  headingLevel?: "h2" | "h3";
  className?: string;
}) {
  const say = useSay();
  return (
    <Reveal className={className}>
      <article className={CARD}>
        <IconWrap name={icon} />
        <Heading className={clsx(ty("heading"), "w-full")}>{title}</Heading>
        <p className={clsx(ty("body"), "w-full", PROSE)}>{say(body)}</p>
        {children}
      </article>
    </Reveal>
  );
}

/** Numbered steps inside a card. */
export function Steps({ steps }: { steps: readonly string[] }) {
  const say = useSay();
  return (
    <ol className="m-0 flex w-full list-none flex-col gap-2 p-0">
      {steps.map((step, index) => (
        <li key={step} className="flex items-start gap-3">
          <span
            aria-hidden="true"
            className={clsx(
              ty("label", INK.accent),
              "grid size-6 shrink-0 place-items-center rounded-full bg-ln-accent-tint",
            )}
          >
            {index + 1}
          </span>
          <span
            className={clsx(ty("bodyPrimary"), "min-w-0 flex-1 pt-0.5", PROSE)}
          >
            {say(step)}
          </span>
        </li>
      ))}
    </ol>
  );
}

/** The neutral list mark: a tinted dot. The green check is kept for what is granted or done. */
function ListMark({
  pop = false,
  className,
}: {
  pop?: boolean;
  className?: string;
}) {
  return (
    <span
      aria-hidden="true"
      data-mark="dot"
      data-pop={pop ? "" : undefined}
      className={clsx(
        "grid size-6 shrink-0 place-items-center rounded-full bg-ln-accent-tint",
        className,
      )}
    >
      <span className="size-1.5 rounded-full bg-ln-accent" />
    </span>
  );
}

/** Other places to start inside a card, any one of which is taken: never numbered. */
export function Options({ options }: { options: readonly string[] }) {
  const say = useSay();
  return (
    <ul
      data-options=""
      className="m-0 flex w-full list-none flex-col gap-2 p-0"
    >
      {options.map((option) => (
        <li key={option} className="flex items-start gap-3">
          <ListMark />
          <span
            className={clsx(ty("bodyPrimary"), "min-w-0 flex-1 pt-0.5", PROSE)}
          >
            {say(option)}
          </span>
        </li>
      ))}
    </ul>
  );
}

/** The Trust check rows: a mark, a title and its line, hairlines between. The check says done; the neutral mark (the neutral Pill's ground and ink) only lists. */
export function FactList({
  facts,
  labelledBy,
  mark = "check",
  className,
}: {
  facts: readonly PublicFact[];
  labelledBy?: string;
  mark?: "check" | "neutral";
  className?: string;
}) {
  const say = useSay();
  return (
    <Reveal
      as="ul"
      data-list="facts"
      aria-labelledby={labelledBy}
      className={clsx(
        "m-0 flex list-none flex-col rounded-2xl border border-ln-line bg-ln-raised px-4 py-1",
        className,
      )}
    >
      {facts.map((fact, index) => (
        <li
          key={fact.title}
          className={clsx(
            "flex items-start gap-3 py-4",
            index > 0 && "border-t border-ln-line",
          )}
        >
          {mark === "check" ? (
            <span
              data-pop=""
              data-mark="check"
              className="mt-px grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint"
            >
              <CheckMark className="text-ln-fits" />
            </span>
          ) : (
            <span
              data-pop=""
              data-mark="neutral"
              aria-hidden="true"
              className="mt-px grid size-6 shrink-0 place-items-center rounded-full bg-ln-ground"
            >
              <span className="size-1.5 rounded-full bg-ln-text-2" />
            </span>
          )}
          <span className="flex min-w-0 flex-1 flex-col gap-1">
            <span className={clsx(ty("bodyStrong"), TITLE)}>{fact.title}</span>
            <span className={clsx(ty("body"), PROSE)}>{say(fact.body)}</span>
          </span>
        </li>
      ))}
    </Reveal>
  );
}

const isExternal = (href: string) => /^(https?:|mailto:|tel:)/.test(href);

/** A text link of the public pages, in the footer links' hover and focus. */
export function TextLink({
  href,
  children,
  className,
}: {
  href: string;
  children: ReactNode;
  className?: string;
}) {
  const external = /^https?:/.test(href);
  return (
    <a
      href={href}
      {...(external ? { target: "_blank", rel: "noreferrer" } : {})}
      className={clsx(
        ty("bodyStrong", INK.accent),
        "-mx-2 inline-flex min-h-11 cursor-pointer items-center rounded-lg px-2 break-all",
        MOTION,
        FOCUS,
        "hover:bg-ln-accent-tint active:bg-ln-line",
        className,
      )}
    >
      {children}
    </a>
  );
}

/** Rows of related pages: each a title and a line, a link when it has a target. */
export function LinkList({
  links,
  labelledBy,
}: {
  links: readonly PublicLink[];
  labelledBy?: string;
}) {
  const say = useSay();
  return (
    <Reveal
      as="ul"
      aria-labelledby={labelledBy}
      className="m-0 flex list-none flex-col rounded-2xl border border-ln-line bg-ln-raised p-1"
    >
      {links.map((link, index) => {
        const inner = (
          <>
            <span className="flex min-w-0 flex-1 flex-col gap-1">
              <span className={clsx(ty("bodyStrong"), TITLE)}>
                {link.title}
              </span>
              <span className={clsx(ty("body"), PROSE)}>{say(link.body)}</span>
            </span>
            {link.href ? (
              <Glyph name="chevron-down" className="-rotate-90" />
            ) : null}
          </>
        );
        return (
          <li
            key={link.title}
            className={clsx(index > 0 && "border-t border-ln-line")}
          >
            {link.href ? (
              <a
                href={link.href}
                {...(isExternal(link.href)
                  ? { target: "_blank", rel: "noreferrer" }
                  : {})}
                className={clsx(
                  "flex min-h-11 cursor-pointer items-center gap-3 rounded-2xl px-3 py-4",
                  MOTION,
                  FOCUS,
                  "hover:bg-ln-accent-tint active:bg-ln-line",
                )}
              >
                {inner}
              </a>
            ) : (
              <div className="flex items-center gap-3 px-3 py-4">{inner}</div>
            )}
          </li>
        );
      })}
    </Reveal>
  );
}
