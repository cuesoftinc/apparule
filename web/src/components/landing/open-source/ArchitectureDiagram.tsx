"use client";

import { N_, tNow } from "@/i18n/marker";
import { Pressable } from "@/components/ui/Pressable";
import {
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import clsx from "clsx";
import { webglAvailable } from "@/components/body-viewer/webgl";
import { FOCUS, MOTION, TYPE } from "../landing-type";
import { motionMode } from "../motion/env";
import {
  CARD_INSET,
  cardHeight,
  layoutFor,
  layoutNodes,
  COMPACT_NAME,
  nameMaxPx,
  openDepth,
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
import { claimGl, dropGl, type GlHolder } from "../gl-slot";

// idle until the map is near the view: no "Loading" line stands in for it
type Status = "idle" | "loading" | "ready" | "unavailable";

/** The wide map's strip under the scene where the card docks, px: the card never covers the map. */
const WIDE_STRIP = 76;
/** A first guess at a card's height in the bands, px, before it is measured. */
const CARD_GUESS = 120;
const ARROW: Record<LinkKind, string> = {
  request: "text-ln-accent",
  event: "text-ln-text",
  data: "text-ln-fits",
};

function describe(node: ArchNode): string {
  const zone = zoneOf(node.group);
  const where =
    zone.groups.length > 1
      ? `${tNow(zone.label)}, ${tNow(groupOf(node.group).label)}`
      : tNow(zone.label);
  return `${where}. ${tNow(node.role)}`;
}

/** The component's illustration, in the theme the page shows (both are in the page; CSS shows one). */
function ArchIcon({ node, className }: { node: ArchNode; className?: string }) {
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
      aria-label={N_("Connections")}
      className={clsx(
        visible
          ? "mt-6 grid list-none gap-x-6 gap-y-1 p-0 min-[744px]:grid-cols-2"
          : "sr-only",
      )}
    >
      {LINKS.map((link) => (
        <li key={link.id} className={TYPE.caption}>
          {nodeById(link.from).label}{" "}
          <span className="inline-block rtl:-scale-x-100">
            {link.both ? "⇄" : "→"}
          </span>{" "}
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
  const compactRef = useRef(false);
  /** Bands: the tile whose card has ground opened under its row, and how deep. */
  const openRef = useRef<{ id: string; depth: number } | null>(null);
  const relayout = useRef<() => void>(() => {});
  const canvasH = useRef(0);
  const [status, setStatus] = useState<Status>("idle");
  const [height, setHeight] = useState<number | null>(null);
  const [mode, setMode] = useState<LayoutOptions["kind"]>("wide");
  const [hover, setHover] = useState<string | null>(null);
  const [focused, setFocused] = useState<string | null>(null);
  const [pinned, setPinned] = useState<string | null>(null);
  const cardId = useId();
  const active = pinned ?? hover ?? null;
  // The wide map docks the card in its strip for a hover too; the bands open ground for a pinned tile only.
  const carded = mode === "wide" ? active : pinned;
  const activeRef = useRef<string | null>(null);

  // Hover and focus lift a tile; a pinned tile keeps its card until it is dismissed.
  useEffect(() => {
    activeRef.current = carded;
    sceneRef.current?.setHover(active ?? focused);
    invalidate.current();
  }, [active, carded, focused, status]);

  // Bands: pinning a tile opens ground under its row for the card (sized once the card is measured); unpinning closes it.
  useLayoutEffect(() => {
    if (status !== "ready" || mode !== "bands") {
      if (openRef.current) {
        openRef.current = null;
        relayout.current();
      }
      return;
    }
    const current = openRef.current?.id ?? null;
    if (current === pinned) return;
    const proj = projection.current;
    const card = cardRef.current;
    // Measure the card at the width it will take (its band's) before opening the ground, so the map moves once.
    let tall = CARD_GUESS;
    if (pinned && card && proj?.band) {
      card.style.width = `${(proj.band - CARD_INSET * 2).toFixed(0)}px`;
      tall = card.offsetHeight || CARD_GUESS;
    }
    openRef.current = pinned
      ? { id: pinned, depth: openDepth(tall, proj?.icon ?? 60, "bands") }
      : null;
    relayout.current();
  }, [pinned, mode, status]);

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
      // Placed by the translate property, applied after the pressed scale, so the scale shrinks the name in place
      // instead of pulling it toward the corner (which moved it out from under a finger and lost the tap); a moving
      // translate is no layout shift, as left and top were while the map follows the scroll.
      name.style.translate = `calc(${point.x.toFixed(1)}px - 50%) ${(point.y + 3).toFixed(1)}px`;
      // A name may take the tile's width plus the lane beside it.
      const compact = compactRef.current;
      name.style.fontSize = compact ? `${COMPACT_NAME.font}px` : "";
      name.style.lineHeight = compact ? `${COMPACT_NAME.line}px` : "";
      name.style.paddingInline = compact ? `${COMPACT_NAME.pad}px` : "";
      name.style.maxWidth = `${nameMaxPx(modeRef.current, point.w).toFixed(0)}px`;
      // The tile's extent on screen, for the checks that nothing covers it.
      name.dataset.tileTop = point.top.toFixed(1);
      name.dataset.tileW = point.w.toFixed(1);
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
      if (!id) {
        card.style.visibility = "hidden";
      } else if (modeRef.current === "wide") {
        // Docked in the strip under the scene, across the map.
        card.style.width = `${Math.max(200, frame.clientWidth - 32)}px`;
        card.style.visibility = "visible";
        card.style.transform = `translate(16px, ${(canvasH.current + 8).toFixed(0)}px)`;
      } else {
        const open = proj.open;
        if (!open || openRef.current?.id !== id) {
          card.style.visibility = "hidden";
        } else {
          // On the ground opened under the tile's row, as wide as its band.
          const w = Math.max(160, open.right - open.left - CARD_INSET * 2);
          card.style.width = `${w.toFixed(0)}px`;
          card.style.transform = `translate(${(open.left + CARD_INSET).toFixed(0)}px, ${(open.top + CARD_INSET).toFixed(0)}px)`;
          // Once measured at its real width, the ground is made as deep as the card needs; until then the card stays
          // hidden, so it is never seen over a row.
          const need = card.offsetHeight + CARD_INSET * 2;
          const have = open.bottom - open.top;
          // It fits when it lies inside the ground with little to spare (a few px either way do not move the map).
          const fits =
            card.offsetHeight > 0 && need <= have + 1 && have - need <= 20;
          card.style.visibility = fits ? "visible" : "hidden";
          if (!fits && card.offsetHeight > 0) {
            openRef.current = {
              id,
              depth: openDepth(card.offsetHeight, proj.icon, "bands"),
            };
            queueMicrotask(() => relayout.current());
          }
        }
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
    let base: LayoutOptions | null = null;
    // Lays the map out again (the bands with any ground opened for a card) and sizes the card to hold it.
    const lay = () => {
      if (!base) return;
      const open = base.kind === "bands" ? openRef.current : null;
      // names are laid at the size they are drawn at this width, so arrows keep off a name wider than its tile
      const drawn = { ...base, widthPx: width };
      layout = layoutNodes(open ? { ...drawn, open } : drawn);
      compactRef.current = !!layout.compact;
      scene?.setLayout(layout);
      const h = cardHeight(width, layout);
      canvasH.current = h;
      setHeight(h);
      // The camera takes the new height at once, so nothing is placed against the old frame while the page catches up.
      scene?.resize(width, h);
      request();
    };
    relayout.current = lay;
    const measure = () => {
      const w = Math.round(frame.clientWidth);
      if (w < 2) return;
      const options = layoutFor(w, window.innerWidth);
      const key = `${options.kind}:${options.columns ?? 0}`;
      const changed = key !== layoutKey;
      if (changed || w !== width) {
        width = w;
        if (changed) {
          layoutKey = key;
          base = options;
          if (options.kind !== "bands") openRef.current = null;
          modeRef.current = options.kind;
          setMode(options.kind);
          lay();
        } else if (layout) {
          const h = cardHeight(w, layout);
          canvasH.current = h;
          setHeight(h);
        }
      }
      requestAnimationFrame(() => {
        if (disposed || !scene) return;
        scene.resize(canvas.clientWidth, canvas.clientHeight);
        request();
      });
    };

    const start = async () => {
      setStatus("loading");
      try {
        const mod = await import("./architecture/scene");
        if (disposed || !started) return;
        claimGl(holder);
        readTheme = mod.readMapTheme;
        scene = mod.createMapScene(canvas, {
          lite: window.matchMedia("(width < 744px)").matches,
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
    // the page's one WebGL context (gl-slot): a scene coming back in view
    // takes it, and the map starts again when it is next near the view
    const holder: GlHolder = {
      release() {
        scene?.dispose();
        scene = null;
        sceneRef.current = null;
        started = false;
        setStatus("idle");
      },
    };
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
      dropGl(holder);
      sceneRef.current = null;
      invalidate.current = () => {};
      relayout.current = () => {};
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

  const shown = carded ? nodeById(carded) : null;
  const unavailable = status === "unavailable";
  // The wide map keeps a strip under the scene for the card; the bands open ground inside the map instead.
  const reserve = mode === "wide" ? WIDE_STRIP : 0;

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
          "relative w-full overflow-hidden rounded-2xl border border-ln-line bg-ln-raised",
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
                {N_("Loading the architecture map")}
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
                  "pointer-events-none absolute start-0 top-0 whitespace-nowrap",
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
                    "pointer-events-none absolute start-0 top-0 whitespace-nowrap",
                    status !== "ready" && "opacity-0",
                  )}
                >
                  {group.label}
                </span>
              ),
            )}
            <ul
              aria-label={N_("Architecture services")}
              className="pointer-events-none absolute inset-0 m-0 list-none p-0"
            >
              {NODES.map((node) => (
                <li key={node.id} className="contents">
                  <Pressable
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
                      "pointer-events-auto absolute start-0 top-0 h-7 pointer-coarse:h-11 cursor-pointer truncate rounded-full px-2 hover:bg-ln-accent-tint active:bg-ln-pressed",
                      pinned === node.id && "bg-ln-accent-tint",
                      status !== "ready" && "opacity-0",
                    )}
                  >
                    {node.label}
                  </Pressable>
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
              aria-label={
                shown
                  ? tNow("{name} details", { name: shown.label })
                  : undefined
              }
              aria-hidden={shown ? undefined : true}
              style={{ visibility: "hidden" }}
              className={clsx(
                "pointer-events-none absolute start-0 top-0 z-10 rounded-2xl border border-ln-line bg-ln-surface p-3",
                mode === "wide" ? "py-2.5" : "shadow-lg",
                !shown && "hidden",
              )}
            >
              {shown && mode === "wide" ? (
                <div className="flex items-center gap-3">
                  <ArchIcon node={shown} className="size-10 shrink-0" />
                  <p className={clsx(TYPE.bodyStrong, "shrink-0")}>
                    {shown.label}{" "}
                    <span className={TYPE.caption}>{shown.tech}</span>
                  </p>
                  <p className={clsx(TYPE.body, "min-w-0")}>{shown.role}</p>
                </div>
              ) : shown ? (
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
            {mode === "wide" && !shown && status === "ready" ? (
              <p
                data-testid="architecture-hint"
                style={{ top: (height ?? 0) + 8, height: WIDE_STRIP - 16 }}
                className={clsx(
                  TYPE.caption,
                  "pointer-events-none absolute inset-x-4 grid place-items-center rounded-2xl border border-dashed border-ln-line",
                )}
              >
                {N_("Hover or tap a component for what it does")}
              </p>
            ) : null}
            <LinkList visible={false} />
          </>
        )}
      </div>
      <ul
        aria-label={N_("Legend")}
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
        {unavailable || mode === "wide" ? null : (
          <li className={TYPE.caption}>
            {N_("Tap a component for what it does")}
          </li>
        )}
      </ul>
    </div>
  );
}
