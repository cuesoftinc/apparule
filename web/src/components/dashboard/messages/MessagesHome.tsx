"use client";

// The right pane at /dashboard/messages: the "Your messages" prompt, drawn
// from the first frame (it holds nothing the inbox loads). The prompt's state area
// always starts where the inbox's body starts (under its search and tabs),
// so a state shown in the inbox sits on the prompt's line and the prompt
// stays put when the inbox changes folder or filter.
import { useLayoutEffect, useRef, useState } from "react";
import { NoChatSelected } from "./InboxPane";
import { useMessages } from "./messages-context";

function useInboxStateTop(listKey: string) {
  const ref = useRef<HTMLDivElement | null>(null);
  const [inset, setInset] = useState(0);
  useLayoutEffect(() => {
    const pane = ref.current;
    const frame = pane?.closest("[data-messages-frame]");
    if (!pane || !frame) return;
    const state = frame.querySelector("[data-messages-list] [data-inbox-body]");
    const measure = () => {
      const own = pane.getBoundingClientRect();
      const r = state?.getBoundingClientRect();
      setInset(
        r && r.width > 0 && own.width > 0 ? Math.max(0, r.top - own.top) : 0,
      );
    };
    measure();
    const observer =
      state && typeof ResizeObserver !== "undefined"
        ? new ResizeObserver(measure)
        : null;
    if (state) observer?.observe(state);
    window.addEventListener("resize", measure);
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, [listKey]);
  return { ref, inset };
}

export function MessagesHome() {
  const { openCompose, listKey } = useMessages();
  const { ref, inset } = useInboxStateTop(listKey);
  return (
    <div ref={ref} className="flex min-h-0 flex-1 flex-col">
      <NoChatSelected onNew={openCompose} topInset={inset} />
    </div>
  );
}
