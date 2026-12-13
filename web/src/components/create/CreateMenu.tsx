"use client";

// Create menu (Figma "Create Menu · Designer" and "· Buyer"): a popover beside
// the rail's Create item, or under the plus of a phone header. Story for
// everyone; Look, Reel, Host an Event and Go Live for designers, as in the app's Create
// sheet (a buyer sees one row).
import { Pressable } from "@/components/ui/Pressable";
import * as RadixPopover from "@radix-ui/react-popover";
import {
  Calendar,
  Camera,
  PenTool,
  Radio,
  Shirt,
  Video,
  type IconComponent,
} from "@/components/icons";
import { useMemo, useRef, type KeyboardEvent } from "react";
import { useCapabilities } from "@/controllers/use-capabilities";
import { CAPABILITY_COPY } from "@/models/entities/capabilities";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export type CreateChoice =
  "story" | "look" | "reel" | "sketch" | "event" | "live";

const ROWS: { key: CreateChoice; label: string; icon: IconComponent }[] = [
  { key: "story", label: N_("Story"), icon: Camera },
  { key: "look", label: N_("Look"), icon: Shirt },
  { key: "reel", label: N_("Reel"), icon: Video },
  { key: "sketch", label: N_("Sketch to 3D"), icon: PenTool },
  { key: "event", label: N_("Host an Event"), icon: Calendar },
  { key: "live", label: N_("Go Live"), icon: Radio },
];

export function CreateMenu({
  anchor,
  open,
  designer,
  organiser = false,
  onChoose,
  onClose,
}: {
  /** The control that opened the menu (kept while the menu closes). */
  anchor: HTMLElement | null;
  open: boolean;
  designer: boolean;
  /** An organiser aged 18 and over: Story, Host an Event and Go Live. */
  organiser?: boolean;
  onChoose: (choice: CreateChoice) => void;
  onClose: () => void;
}) {
  const t = useT();
  const list = useRef<HTMLDivElement>(null);
  const anchorRef = useMemo(() => ({ current: anchor }), [anchor]);
  const header = anchor?.closest("header") != null;
  const capabilities = useCapabilities();
  // Every row stores something: a Story or a Look needs the upload gate, a Reel
  // the transcoder behind it, Go Live the live channel. A row the deployment cannot take is not drawn.
  const offered = ROWS.filter(({ key }) =>
    key === "reel"
      ? capabilities.reels
      : key === "live"
        ? capabilities.live
        : capabilities.uploads_images,
  );
  const rows = designer
    ? offered
    : offered.filter(
        ({ key }) =>
          key === "story" || (organiser && (key === "live" || key === "event")),
      );

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
    event.preventDefault();
    const items = [
      ...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ??
        []),
    ];
    const at = items.indexOf(document.activeElement as HTMLElement);
    const step = event.key === "ArrowDown" ? 1 : -1;
    items[(at + step + items.length) % items.length]?.focus();
  };

  return (
    <RadixPopover.Root
      open={open && anchor !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
    >
      <RadixPopover.Anchor virtualRef={anchorRef} />
      <RadixPopover.Portal>
        <RadixPopover.Content
          side={header ? "bottom" : "right"}
          align="start"
          sideOffset={header ? 4 : 16}
          alignOffset={header ? 4 : -8}
          collisionPadding={12}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            if (anchor?.isConnected) anchor.focus();
          }}
          className="z-40 w-[min(320px,calc(100vw-24px))] rounded-2xl border border-border bg-bg-elev p-1 shadow-lg outline-none"
        >
          <div
            ref={list}
            role="menu"
            aria-label={t("Create")}
            onKeyDown={onKeyDown}
            data-testid="create-menu"
          >
            {rows.length === 0 ? (
              <p
                role="status"
                data-testid="create-unavailable"
                className="px-4 py-3 text-body text-text-2"
              >
                {CAPABILITY_COPY.uploads_images.title}
              </p>
            ) : null}
            {rows.map(({ key, label, icon: Icon }) => (
              <Pressable
                key={key}
                type="button"
                role="menuitem"
                data-testid={`create-${key}`}
                onClick={() => onChoose(key)}
                className="flex h-12 w-full cursor-pointer items-center gap-3 rounded-card px-4 text-start text-body text-text transition-colors duration-120 ease-standard hover:bg-hover focus-visible:bg-hover active:bg-pressed motion-reduce:transition-none"
              >
                <Icon size={20} aria-hidden />
                {label}
              </Pressable>
            ))}
          </div>
        </RadixPopover.Content>
      </RadixPopover.Portal>
    </RadixPopover.Root>
  );
}
