"use client";

import { useCallback, useEffect, useId, useRef, useState } from "react";
import clsx from "clsx";
import { webglAvailable } from "@/components/body-viewer/webgl";
import { FOCUS, MOTION, TYPE } from "../landing-type";
import { motionMode } from "../motion/env";
import {
  cardHeight,
  layoutFor,
  layoutNodes,
  sectionProgress,
  type Layout,
  type LayoutOptions,
} from "./architecture/layout";
import type { MapScene, Projection } from "./architecture/scene";
import {
  GROUPS,
  LINKS,
  LINK_KINDS,
  NODES,
  groupOf,
  nodeById,
  type ArchNode,
  type LinkKind,
} from "./architecture/services";

type Status = "loading" | "ready" | "unavailable";

const CARD_W = 232;
const SWATCH: Record<LinkKind, string> = {
  request: "bg-ln-accent",
  event: "bg-ln-text",
  data: "bg-ln-fits",
};

function describe(node: ArchNode): string {
  return `${groupOf(node.group).label}. ${node.role}`;
}

// The connections as text: the map's links for a screen reader, and the whole picture when WebGL is missing.
function LinkList({ visible }: { visible: boolean }) {
  return (
    <ul
      aria-label="Connections"
      className={clsx(
        visible
          ? "mt-6 grid list-none gap-x-6 gap-y-1 p-0 min-[744px]:grid-cols-2"
          : "sr-only",
      )}
    >
      {LINKS.map((link) => (
        <li key={link.id} className={TYPE.caption}>
          {nodeById(link.from).label} {link.both ? "⇄" : "→"}{" "}
          {nodeById(link.to).label}: {link.label} ({LINK_KINDS[link.kind]})
        </li>
      ))}
    </ul>
  );
}

// No WebGL: the same services and connections as plain grouped lists.
function ServiceLists() {
  return (
    <div className="flex flex-col gap-5 p-5">
      {GROUPS.map((group) => (
        <div key={group.id} role="group" aria-labelledby={`arch-g-${group.id}`}>
          <h3 id={`arch-g-${group.id}`} className={TYPE.label}>
            {group.label}
          </h3>
          <ul className="mt-2 grid list-none gap-2 p-0 min-[744px]:grid-cols-2">
            {NODES.filter((n) => n.group === group.id).map((node) => (
              <li
                key={node.id}
                data-node={node.id}
                className="rounded-xl border border-ln-line bg-ln-surface px-3 py-2"
              >
                <p className={TYPE.bodyStrong}>
                  {node.label} <span className={TYPE.caption}>{node.tech}</span>
                </p>
                <p className={TYPE.body}>{node.role}</p>
              </li>
            ))}
          </ul>
        </div>
      ))}
      <LinkList visible />
    </div>
  );
}

// Open Source Self-Host architecture: every service as a glassy block on a soft stage, grouped by layer, with
// requests and Kafka events running along the links as moving light. Hover, tap or focus a block for its role.
export function ArchitectureDiagram() {
  const frameRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const chips = useRef(new Map<string, HTMLElement>());
  const groupLabels = useRef(new Map<string, HTMLElement>());
  const cardRef = useRef<HTMLDivElement>(null);
  const sceneRef = useRef<MapScene | null>(null);
  const invalidate = useRef<() => void>(() => {});
  const projection = useRef<Projection | null>(null);
  const [status, setStatus] = useState<Status>("loading");
  const [height, setHeight] = useState<number | null>(null);
  const [mode, setMode] = useState<LayoutOptions["kind"]>("wide");
  const [hover, setHover] = useState<string | null>(null);
  const [focused, setFocused] = useState<string | null>(null);
  const [pinned, setPinned] = useState<string | null>(null);
  const cardId = useId();
  const active = pinned ?? hover ?? null;
  const activeRef = useRef<string | null>(null);

  // Hover and focus lift a block; a pinned block keeps its card until it is dismissed.
  useEffect(() => {
    activeRef.current = active;
    sceneRef.current?.setHover(active ?? focused);
    invalidate.current();
  }, [active, focused, status]);

  const place = useCallback(() => {
    const proj = projection.current;
    const frame = frameRef.current;
    if (!proj || !frame) return;
    for (const point of proj.nodes) {
      const chip = chips.current.get(point.id);
      if (!chip) continue;
      chip.style.transform = `translate(${point.x.toFixed(1)}px, ${point.y.toFixed(1)}px) translate(-50%, -50%)`;
      chip.style.maxWidth = `${Math.max(140, point.w * 1.1).toFixed(0)}px`;
    }
    for (const point of proj.groups) {
      const label = groupLabels.current.get(point.id);
      if (label)
        label.style.transform = `translate(${point.x.toFixed(1)}px, ${point.y.toFixed(1)}px) translate(-50%, -50%)`;
    }
    const card = cardRef.current;
    const id = activeRef.current;
    if (card) {
      const point = proj.nodes.find((p) => p.id === id);
      if (!point) {
        card.style.visibility = "hidden";
      } else {
        const w = frame.clientWidth;
        const h = card.offsetHeight || 84;
        const left = Math.min(
          Math.max(8, point.x - CARD_W / 2),
          w - CARD_W - 8,
        );
        const above = point.y - h - 26;
        const top = above >= 8 ? above : point.y + 26;
        card.style.visibility = "visible";
        card.style.transform = `translate(${left.toFixed(0)}px, ${top.toFixed(0)}px)`;
      }
    }
  }, []);

  useEffect(() => {
    const frame = frameRef.current;
    const canvas = canvasRef.current;
    if (!frame || !canvas) return;
    if (!webglAvailable()) {
      queueMicrotask(() => setStatus("unavailable"));
      return;
    }
    let disposed = false;
    let visible = false;
    let raf = 0;
    let scene: MapScene | null = null;
    let width = 0;
    let layoutKey = "";
    let layout: Layout | null = null;
    const t0 = performance.now();
    let last = t0;
    let motion = motionMode() === "on";
    const scope = () => frame.closest(".landing") ?? frame;
    let readTheme:
      | ((
          el: Element,
        ) => ReturnType<typeof import("./architecture/scene").readMapTheme>)
      | null = null;

    const tick = (now: number) => {
      raf = 0;
      if (!scene || disposed) return;
      const dt = Math.min(0.1, (now - last) / 1000);
      last = now;
      const moving = scene.frame((now - t0) / 1000, dt);
      projection.current = scene.project();
      place();
      if ((motion && visible) || moving) raf = requestAnimationFrame(tick);
    };
    const request = () => {
      if (!raf && scene && !disposed) raf = requestAnimationFrame(tick);
    };
    invalidate.current = request;

    const updateProgress = () => {
      if (!scene) return;
      const rect = frame.getBoundingClientRect();
      scene.setProgress(
        sectionProgress(rect.top, rect.height, window.innerHeight),
      );
      request();
    };
    const updateTheme = () => {
      if (!scene || !readTheme) return;
      scene.setTheme(readTheme(scope()));
      request();
    };
    const updateMotion = () => {
      motion = motionMode() === "on";
      scene?.setMotion(motion);
      request();
    };
    const measure = () => {
      const w = Math.round(frame.clientWidth);
      if (w < 2) return;
      const options = layoutFor(w, window.innerWidth);
      const key = `${options.kind}:${options.columns ?? 0}`;
      const changed = key !== layoutKey;
      if (changed || w !== width) {
        if (changed) {
          layoutKey = key;
          layout = layoutNodes(options);
          setMode(options.kind);
          scene?.setLayout(layout);
        }
        width = w;
        if (layout) setHeight(cardHeight(w, layout, options.kind));
      }
      requestAnimationFrame(() => {
        if (disposed || !scene) return;
        scene.resize(frame.clientWidth, frame.clientHeight);
        request();
      });
    };

    const start = async () => {
      try {
        const mod = await import("./architecture/scene");
        if (disposed) return;
        readTheme = mod.readMapTheme;
        scene = mod.createMapScene(canvas, {
          lite: window.matchMedia("(max-width: 743px)").matches,
          motion,
        });
        sceneRef.current = scene;
        scene.setTheme(readTheme(scope()));
        measure();
        if (layout) scene.setLayout(layout);
        scene.setHover(activeRef.current);
        setStatus("ready");
        updateProgress();
      } catch {
        if (!disposed) setStatus("unavailable");
      }
    };

    let started = false;
    const io = new IntersectionObserver(
      (entries) => {
        visible = entries.some((e) => e.isIntersecting);
        if (visible && !started) {
          started = true;
          void start();
        }
        if (visible) request();
      },
      { rootMargin: "200px 0px" },
    );
    io.observe(frame);
    const ro = new ResizeObserver(measure);
    ro.observe(frame);
    const watch = new MutationObserver(updateTheme);
    watch.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });
    const dark = window.matchMedia("(prefers-color-scheme: dark)");
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)");
    dark.addEventListener("change", updateTheme);
    reduce.addEventListener("change", updateMotion);
    window.addEventListener("scroll", updateProgress, { passive: true });

    return () => {
      disposed = true;
      cancelAnimationFrame(raf);
      io.disconnect();
      ro.disconnect();
      watch.disconnect();
      dark.removeEventListener("change", updateTheme);
      reduce.removeEventListener("change", updateMotion);
      window.removeEventListener("scroll", updateProgress);
      scene?.dispose();
      sceneRef.current = null;
      invalidate.current = () => {};
    };
  }, [place]);

  // Escape or a tap outside closes a pinned card.
  useEffect(() => {
    if (!pinned) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") setPinned(null);
    };
    const onDown = (event: PointerEvent) => {
      if (!frameRef.current?.contains(event.target as Node)) setPinned(null);
    };
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onDown);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("pointerdown", onDown);
    };
  }, [pinned]);

  const pickAt = (event: React.PointerEvent<HTMLCanvasElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    return (
      sceneRef.current?.pick(
        event.clientX - rect.left,
        event.clientY - rect.top,
      ) ?? null
    );
  };

  const shown = active ? nodeById(active) : null;
  const unavailable = status === "unavailable";

  return (
    <div
      data-testid="architecture-diagram"
      data-status={status}
      data-layout={mode}
      className="w-full"
    >
      <div
        ref={frameRef}
        style={!unavailable && height ? { height } : undefined}
        className={clsx(
          "relative w-full overflow-hidden rounded-[20px] border border-ln-line bg-ln-raised",
          !unavailable && !height && "h-[640px] lg:h-[560px]",
        )}
      >
        {unavailable ? (
          <ServiceLists />
        ) : (
          <>
            <canvas
              ref={canvasRef}
              aria-hidden="true"
              data-testid="architecture-canvas"
              className={clsx(
                "absolute inset-0 block size-full touch-pan-y",
                hover ? "cursor-pointer" : "cursor-default",
              )}
              onPointerMove={(event) => {
                if (event.pointerType === "touch") return;
                const id = pickAt(event);
                setHover((prev) => (prev === id ? prev : id));
              }}
              onPointerLeave={() => setHover(null)}
              onPointerUp={(event) => {
                const id = pickAt(event);
                setPinned((prev) => (id && prev !== id ? id : null));
                if (event.pointerType === "touch") setHover(null);
              }}
            />
            {status === "loading" ? (
              <p
                className={clsx(
                  TYPE.caption,
                  "pointer-events-none absolute inset-0 grid place-items-center",
                )}
              >
                Loading the architecture map
              </p>
            ) : null}
            {GROUPS.map((group) => (
              <span
                key={group.id}
                aria-hidden="true"
                ref={(el) => {
                  if (el) groupLabels.current.set(group.id, el);
                }}
                className={clsx(
                  TYPE.label,
                  "pointer-events-none absolute left-0 top-0 whitespace-nowrap",
                  status !== "ready" && "opacity-0",
                )}
              >
                {group.label}
              </span>
            ))}
            <ul
              aria-label="Architecture services"
              className="pointer-events-none absolute inset-0 m-0 list-none p-0"
            >
              {NODES.map((node) => (
                <li key={node.id} className="contents">
                  <button
                    type="button"
                    ref={(el) => {
                      if (el) chips.current.set(node.id, el);
                    }}
                    data-node={node.id}
                    aria-expanded={pinned === node.id}
                    aria-describedby={`${cardId}-${node.id}`}
                    onPointerEnter={(event) => {
                      if (event.pointerType !== "touch") setHover(node.id);
                    }}
                    onPointerLeave={() => setHover(null)}
                    onFocus={(event) => {
                      if (event.currentTarget.matches(":focus-visible"))
                        setFocused(node.id);
                    }}
                    onBlur={() => setFocused(null)}
                    onClick={() =>
                      setPinned((prev) => (prev === node.id ? null : node.id))
                    }
                    className={clsx(
                      TYPE.captionPrimary,
                      FOCUS,
                      MOTION,
                      "pointer-events-auto absolute left-0 top-0 h-7 cursor-pointer truncate rounded-full border border-ln-line bg-ln-surface px-2.5 hover:bg-ln-accent-tint active:scale-[0.97] active:bg-ln-pressed",
                      node.external && "opacity-70",
                      status !== "ready" && "opacity-0",
                    )}
                  >
                    {node.label}
                  </button>
                  <span id={`${cardId}-${node.id}`} className="sr-only">
                    {describe(node)}
                  </span>
                </li>
              ))}
            </ul>
            <div
              ref={cardRef}
              id={cardId}
              data-testid="architecture-card"
              role="group"
              aria-label={shown ? `${shown.label} details` : undefined}
              aria-hidden={shown ? undefined : true}
              style={{ width: CARD_W, visibility: "hidden" }}
              className={clsx(
                "pointer-events-none absolute left-0 top-0 rounded-2xl border border-ln-line bg-ln-surface p-3 shadow-lg",
                !shown && "hidden",
              )}
            >
              {shown ? (
                <>
                  <p className={TYPE.bodyStrong}>
                    {shown.label}{" "}
                    <span className={TYPE.caption}>{shown.tech}</span>
                  </p>
                  <p className={clsx(TYPE.body, "mt-1")}>{shown.role}</p>
                </>
              ) : null}
            </div>
            <LinkList visible={false} />
          </>
        )}
      </div>
      <ul
        aria-label="Legend"
        className="mt-3 flex list-none flex-wrap items-center gap-x-5 gap-y-1 p-0"
      >
        {(Object.keys(LINK_KINDS) as LinkKind[]).map((kind) => (
          <li
            key={kind}
            className={clsx(TYPE.caption, "flex items-center gap-2")}
          >
            <span
              aria-hidden="true"
              className={clsx("h-1.5 w-5 rounded-full", SWATCH[kind])}
            />
            {LINK_KINDS[kind]}
          </li>
        ))}
        {unavailable ? null : (
          <li className={TYPE.caption}>
            Hover or tap a block for what it does
          </li>
        )}
      </ul>
    </div>
  );
}
