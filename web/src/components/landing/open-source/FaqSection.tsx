"use client";

import { Pressable } from "@/components/ui/Pressable";
import { useEffect, useState, useSyncExternalStore } from "react";
import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { Glyph } from "../landing-glyphs";
import { FAQ } from "../open-source-content";
import { MOTION, STATE, ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { Section, SectionHeader } from "../parts";
import { keepDash } from "./dash";
import { OBJECTS } from "../landing-objects";

// An answer runs at most about 62 characters a line (62ch of this face is 770 px, near 94).
const ANSWER = "max-w-[520px]";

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
      <Pressable
        type="button"
        aria-expanded={open}
        aria-controls={`${id}-panel`}
        onClick={onToggle}
        data-text-edge=""
        className={clsx(
          "-mx-2 flex min-h-16 w-[calc(100%+16px)] cursor-pointer items-center justify-between gap-4 rounded-xl px-2 py-4 text-start",
          MOTION,
          STATE.ghost,
          "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-ln-accent",
        )}
      >
        <span data-faq-question="" className={ty("heading")}>
          {keepDash(question)}
        </span>
        <Glyph
          name={open ? "chevron-up" : "chevron-down"}
          data-testid="faq-chevron"
        />
      </Pressable>
      {/* Open and close (§1.5): the panel's row grows from 0fr to 1fr and fades in 200 ms; the chevron flips at once. */}
      <div
        id={`${id}-panel`}
        data-faq-panel=""
        inert={!open}
        className={clsx(
          "grid transition-[grid-template-rows,opacity] duration-200 ease-standard motion-reduce:transition-none",
          open ? "grid-rows-[1fr] opacity-100" : "grid-rows-[0fr] opacity-0",
        )}
      >
        <div className="min-h-0 overflow-hidden">
          <p className={clsx(ty("body"), ANSWER, "pb-5")}>{keepDash(answer)}</p>
        </div>
      </div>
    </div>
  );
}

// FAQ (spec C85 P11c): the title block in cols 1 to 4 and the accordion in
// cols 5 to 12 from 1180, both across the content below it; one row open at
// a time, the first by default; a #faq-n link opens its row. Each question's
// text sits on its column edge, the hover fill reaching 8 px past it.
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
    <Section
      id="faq"
      ground="soft"
      objects={OBJECTS.faq}
      screen
      labelledBy="faq-heading"
    >
      <div
        data-grid="faq"
        className="ln-grid items-start gap-y-(--ln-header-gap)"
      >
        <SectionHeader
          eyebrow={FAQ.eyebrow}
          title={FAQ.title}
          titleId="faq-heading"
          className="col-span-full min-[1180px]:col-[1/5]"
        />
        <Reveal
          media
          data-testid="faq-list"
          className="col-span-full flex flex-col min-[1180px]:col-[5/13]"
        >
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
