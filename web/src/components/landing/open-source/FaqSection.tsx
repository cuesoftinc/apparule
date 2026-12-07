"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { Glyph } from "../landing-glyphs";
import { FAQ } from "../open-source-content";
import { MOTION, ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { Section, SectionHeader } from "../parts";

function subscribeHash(callback: () => void): () => void {
  window.addEventListener("hashchange", callback);
  return () => window.removeEventListener("hashchange", callback);
}

function FaqRow({
  id,
  question,
  answer,
  open,
  onToggle,
}: {
  id: string;
  question: string;
  answer: string;
  open: boolean;
  onToggle: () => void;
}) {
  return (
    <div
      id={id}
      data-state={open ? "expanded" : "collapsed"}
      className="scroll-mt-(--landing-nav-h) border-b border-ln-line"
    >
      <button
        type="button"
        aria-expanded={open}
        aria-controls={`${id}-panel`}
        onClick={onToggle}
        className={clsx(
          "flex w-full cursor-pointer items-center justify-between gap-4 rounded-xl px-5 py-4 text-left",
          MOTION,
          "hover:bg-ln-hover active:bg-ln-pressed",
          "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-ln-accent",
        )}
      >
        <span className={ty("heading")}>{question}</span>
        <Glyph
          name="chevron-down"
          data-testid="faq-chevron"
          className={clsx(MOTION, open && "rotate-180")}
        />
      </button>
      {open ? (
        <p
          id={`${id}-panel`}
          className={clsx(ty("body"), "max-w-[31em] px-5 pb-4")}
        >
          {answer}
        </p>
      ) : null}
    </div>
  );
}

// FAQ: header beside the five rows from lg; one row open at a time, the first by default; a #faq-n link opens its row.
export function FaqSection() {
  const hash = useSyncExternalStore(
    subscribeHash,
    () => window.location.hash.replace("#", ""),
    () => "",
  );
  const deepLink = FAQ.items.some((item) => item.id === hash) ? hash : null;
  const [openId, setOpenId] = useState<string | null>("faq-1");
  const [seenLink, setSeenLink] = useState<string | null>(null);
  if (deepLink !== seenLink) {
    setSeenLink(deepLink);
    if (deepLink) setOpenId(deepLink);
  }

  useEffect(() => {
    if (deepLink)
      document.getElementById(deepLink)?.scrollIntoView({ block: "center" });
  }, [deepLink]);

  return (
    <Section id="faq" tone="ground" labelledBy="faq-heading">
      <div className="grid gap-6 lg:grid-cols-[400px_minmax(0,1fr)] lg:gap-10">
        <SectionHeader
          eyebrow={FAQ.eyebrow}
          title={FAQ.title}
          titleId="faq-heading"
        />
        <Reveal className="flex flex-col">
          {FAQ.items.map((item) => (
            <FaqRow
              key={item.id}
              {...item}
              open={openId === item.id}
              onToggle={() => {
                const open = openId === item.id;
                setOpenId(open ? null : item.id);
                if (!open) track("faq_open", { faq: item.id });
              }}
            />
          ))}
        </Reveal>
      </div>
    </Section>
  );
}
