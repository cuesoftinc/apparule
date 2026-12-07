"use client";

import { useCallback, useEffect, useId, useRef, useState } from "react";
import clsx from "clsx";
import { webglAvailable } from "@/components/body-viewer/webgl";
import { FOCUS, MOTION, TYPE } from "../landing-type";
import { motionMode } from "../motion/env";
import {
  CARD_RESERVE,
  cardHeight,
  cardSpot,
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
  ZONES,
  groupOf,
  iconSrc,
  nodeById,
  zoneOf,
  type ArchNode,
  type GroupId,
  type LinkKind,
} from "./architecture/services";

type Status = "loading" | "ready" | "unavailable";

const CARD_W = 232;
/** Height of a tile's name under it, px. */
const NAME_H = 28;
const ARROW: Record<LinkKind, string> = {
  request: "text-ln-accent",
  event: "text-ln-text",
  data: "text-ln-fits",
};

function describe(node: ArchNode): string {
  const zone = zoneOf(node.group);
  const where =
    zone.groups.length > 1
      ? `${zone.label}, ${groupOf(node.group).label}`
      : zone.label;
  return `${where}. ${node.role}`;
}

/** The component's illustration, in the theme the page shows (both are in the page; CSS shows one). */
export function ArchIcon({
  node,
  className,
}: {
  node: ArchNode;
  className?: string;
}) {
  return (
    <>
      {(["light", "dark"] as const).map((theme) => (
        // eslint-disable-next-line @next/next/no-img-element -- a small static SVG, drawn as it is
        <img
          key={theme}
          src={iconSrc(node.icon, theme === "dark")}
          alt=""
          aria-hidden="true"
          width={96}
          height={96}
          loading="lazy"
          decoding="async"
          data-icon-theme={theme}
          data-icon={node.icon}
          className={clsx("landing-arch-icon", className)}
        />
      ))}
    </>
  );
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

// No WebGL: the same zones, services and connections as plain grouped lists, each service with its illustration.
function ServiceList({ group }: { group: GroupId }) {
  return (
    <ul className="mt-2 grid list-none gap-2 p-0 min-[744px]:grid-cols-2">
      {NODES.filter((n) => n.group === group).map((node) => (
        <li
          key={node.id}
          data-node={node.id}
          className="flex items-start gap-3 rounded-xl border border-ln-line bg-ln-surface px-3 py-2"
        >
          <ArchIcon node={node} className="size-12 shrink-0" />
          <div className="min-w-0">
            <p className={TYPE.bodyStrong}>
              {node.label} <span className={TYPE.caption}>{node.tech}</span>
            </p>
            <p className={TYPE.body}>{node.role}</p>
          </div>
        </li>
      ))}
    </ul>
  );
}

function ServiceLists() {
  return (
    <div className="flex flex-col gap-5 p-5">
      {ZONES.map((zone) => (
        <div
          key={zone.id}
          role="group"
          aria-labelledby={`arch-z-${zone.id}`}
          data-zone={zone.id}
          className={clsx(
            zone.dashed &&
              "rounded-2xl border border-dashed border-ln-line-strong p-4",
          )}
        >
          <h3 id={`arch-z-${zone.id}`} className={TYPE.label}>
            {zone.label}
          </h3>
          {zone.groups.length === 1 ? (
            <ServiceList group={zone.groups[0]} />
          ) : (
            zone.groups.map((group) => (
              <div
                key={group}
                className="mt-3"
                role="group"
                aria-labelledby={`arch-g-${group}`}
              >
                <h4 id={`arch-g-${group}`} className={TYPE.caption}>
                  {groupOf(group).label}
                </h4>
                <ServiceList group={group} />
              </div>
            ))
          )}
        </div>
      ))}
      <LinkList visible />
    </div>
  );
}

// An arrow with its arrowhead, in the colour of its kind of link.
function ArrowSwatch({ kind }: { kind: LinkKind }) {
  return (
    <svg
      aria-hidden="true"
      viewBox="0 0 28 10"
      className={clsx("h-2.5 w-7", ARROW[kind])}
    >
      <line
        x1="1"
        y1="5"
        x2="20"
        y2="5"
        stroke="currentColor"
        strokeWidth="2.5"
        strokeLinecap="round"
      />
      <polygon points="27,5 19,0.8 19,9.2" fill="currentColor" />
    </svg>
  );
}

// Open Source Self-Host architecture: every component as a tile with its illustration and name, inside the zones it
// runs in, with requests, Kafka events and data running along the arrows as moving light. Hover, tap or focus a tile
// for its role.
export function ArchitectureDiagram() {
  const frameRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const names = useRef(new Map<string, HTMLElement>());
  const captions = useRef(new Map<string, HTMLElement>());
  const cardRef = useRef<HTMLDivElement>(null);
  const sceneRef = useRef<MapScene | null>(null);
  const invalidate = useRef<() => void>(() => {});
  const projection = useRef<Projection | null>(null);
  const modeRef = useRef<LayoutOptions["kind"]>("wide");
  const [status, setStatus] = useState<Status>("loading");
  const [height, setHeight] = useState<number | null>(null);
  const [mode, setMode] = useState<LayoutOptions["kind"]>("wide");
  const [hover, setHover] = useState<string | null>(null);
  const [focused, setFocused] = useState<string | null>(null);
  const [pinned, setPinned] = useState<string | null>(null);
  const cardId = useId();
  const active = pinned ?? hover ?? null;
  const activeRef = useRef<string | null>(null);

  // Hover and focus lift a tile; a pinned tile keeps its card until it is dismissed.
  useEffect(() => {
    activeRef.current = active;
    sceneRef.current?.setHover(active ?? focused);
    invalidate.current();
  }, [active, focused, status]);

  const place = useCallback(() => {
    const proj = projection.current;
    const frame = frameRef.current;
    if (!proj || !frame) return;
    // For the crispness check: the illustration's size on screen and the size its texture is drawn at.
    frame.dataset.iconPx = proj.icon.toFixed(1);
    frame.dataset.iconTexture = String(sceneRef.current?.iconTexturePx() ?? 0);
    for (const point of proj.nodes) {
      const name = names.current.get(point.id);
      if (!name) continue;
      // Placed by left and top, not a transform, so the pressed scale shrinks the name in place instead of pulling
      // it toward the corner (which moved it out from under a finger and lost the tap).
      name.style.left = `${point.x.toFixed(1)}px`;
      name.style.top = `${(point.y + 3).toFixed(1)}px`;
      // A name may take the tile's width plus the lane beside it.
      name.style.maxWidth = `${Math.max(124, point.w * 1.7).toFixed(0)}px`;
    }
    for (const point of [...proj.groups, ...proj.zones]) {
      const label = captions.current.get(point.id);
      if (!label) continue;
      const centred = label.dataset.align === "centre";
      label.style.transform = `translate(${point.x.toFixed(1)}px, ${point.y.toFixed(1)}px) translate(${centred ? "-50%" : "0"}, -50%)`;
    }
    const card = cardRef.current;
    const id = activeRef.current;
    if (card) {
      const point = proj.nodes.find((p) => p.id === id);
      if (!point) {
        card.style.visibility = "hidden";
      } else {
        const spot = cardSpot(
          { x: point.x, top: point.top, bottom: point.y + 3 + NAME_H },
          { w: CARD_W, h: card.offsetHeight || 96 },
          { w: frame.clientWidth, h: frame.clientHeight },
          modeRef.current,
        );
        card.style.visibility = "visible";
        card.style.transform = `translate(${spot.left.toFixed(0)}px, ${spot.top.toFixed(0)}px)`;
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
          modeRef.current = options.kind;
          setMode(options.kind);
          scene?.setLayout(layout);
        }
        width = w;
        if (layout) setHeight(cardHeight(w, layout));
      }
      requestAnimationFrame(() => {
        if (disposed || !scene) return;
        scene.resize(canvas.clientWidth, canvas.clientHeight);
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
          onChange: () => invalidate.current(),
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

  const nameAt = (x: number, y: number): string | null => {
    for (const [id, el] of names.current) {
      const r = el.getBoundingClientRect();
      if (x >= r.left && x <= r.right && y >= r.top && y <= r.bottom) return id;
    }
    return null;
  };

  const pickAt = (event: React.MouseEvent<HTMLCanvasElement>) => {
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
  // The bands keep room under the last row for its card, which opens below the tile's name.
  const reserve = mode === "bands" ? CARD_RESERVE : 0;

  return (
    <div
      data-testid="architecture-diagram"
      data-status={status}
      data-layout={mode}
      className="w-full"
    >
      <div
        ref={frameRef}
        data-testid="architecture-frame"
        style={
          !unavailable && height ? { height: height + reserve } : undefined
        }
        className={clsx(
          "relative w-full overflow-hidden rounded-[20px] border border-ln-line bg-ln-raised",
          !unavailable && !height && "h-[640px] lg:h-[620px]",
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
              style={height ? { height } : undefined}
              className={clsx(
                "absolute inset-x-0 top-0 block h-full w-full touch-pan-y",
                hover ? "cursor-pointer" : "cursor-default",
              )}
              onPointerMove={(event) => {
                if (event.pointerType === "touch") return;
                const id = pickAt(event);
                setHover((prev) => (prev === id ? prev : id));
              }}
              onPointerLeave={() => setHover(null)}
              onPointerUp={(event) => {
                if (event.pointerType === "touch") setHover(null);
              }}
              onClick={(event) => {
                // A tap on a tile pins it; so does a tap the browser hands to the canvas from a tile's name (touch
                // adjustment can retarget a tap on a small label to the large element under it).
                const id =
                  pickAt(event) ?? nameAt(event.clientX, event.clientY);
                setPinned((prev) => (id && prev !== id ? id : null));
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
            {ZONES.map((zone) => (
              <span
                key={zone.id}
                aria-hidden="true"
                data-zone={zone.id}
                ref={(el) => {
                  if (el) captions.current.set(zone.id, el);
                }}
                className={clsx(
                  TYPE.label,
                  "pointer-events-none absolute left-0 top-0 whitespace-nowrap",
                  status !== "ready" && "opacity-0",
                )}
              >
                {zone.label}
              </span>
            ))}
            {GROUPS.filter((g) => zoneOf(g.id).groups.length > 1).map(
              (group) => (
                <span
                  key={group.id}
                  aria-hidden="true"
                  data-group={group.id}
                  ref={(el) => {
                    if (el) captions.current.set(group.id, el);
                  }}
                  className={clsx(
                    TYPE.caption,
                    "pointer-events-none absolute left-0 top-0 whitespace-nowrap",
                    status !== "ready" && "opacity-0",
                  )}
                >
                  {group.label}
                </span>
              ),
            )}
            <ul
              aria-label="Architecture services"
              className="pointer-events-none absolute inset-0 m-0 list-none p-0"
            >
              {NODES.map((node) => (
                <li key={node.id} className="contents">
                  <button
                    type="button"
                    ref={(el) => {
                      if (el) names.current.set(node.id, el);
                    }}
                    data-node={node.id}
                    data-icon={node.icon}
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
                      TYPE.label,
                      FOCUS,
                      MOTION,
                      "pointer-events-auto absolute left-0 top-0 h-7 -translate-x-1/2 cursor-pointer truncate rounded-full px-2 hover:bg-ln-accent-tint active:scale-[0.97] active:bg-ln-pressed",
                      pinned === node.id && "bg-ln-accent-tint",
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
                "pointer-events-none absolute left-0 top-0 z-10 rounded-2xl border border-ln-line bg-ln-surface p-3 shadow-lg",
                !shown && "hidden",
              )}
            >
              {shown ? (
                <>
                  <div className="flex items-center gap-2.5">
                    <ArchIcon node={shown} className="size-9 shrink-0" />
                    <p className={TYPE.bodyStrong}>
                      {shown.label}{" "}
                      <span className={TYPE.caption}>{shown.tech}</span>
                    </p>
                  </div>
                  <p className={clsx(TYPE.body, "mt-1.5")}>{shown.role}</p>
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
            <ArrowSwatch kind={kind} />
            {LINK_KINDS[kind]}
          </li>
        ))}
        {unavailable ? null : (
          <li className={TYPE.caption}>
            Hover or tap a component for what it does
          </li>
        )}
      </ul>
    </div>
  );
}
