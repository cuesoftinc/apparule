// A tiny bus so a finished story or Reel can tell the screens that list them
// (the story tray) without those screens knowing about the creators.
const bus = new EventTarget();

export type PostedKind = "story" | "reel";

export function announcePosted(kind: PostedKind): void {
  bus.dispatchEvent(new CustomEvent("posted", { detail: kind }));
}

export function onPosted(listener: (kind: PostedKind) => void): () => void {
  const handler = (event: Event) =>
    listener((event as CustomEvent<PostedKind>).detail);
  bus.addEventListener("posted", handler);
  return () => bus.removeEventListener("posted", handler);
}
