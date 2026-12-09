// The short copy of an order-thread message that a reply shows while it is
// still sending: its words, else "Photo" or "N photos".
import type { ThreadMessage } from "@/models";
import { tNow } from "@/i18n/marker";

export function quoteFor(
  m: ThreadMessage,
): NonNullable<ThreadMessage["reply_to"]> {
  const photos = m.attachments?.length ?? (m.image_url ? 1 : 0);
  return {
    id: m.id,
    kind: photos > 0 ? "image" : "text",
    preview: m.body || tNow("Photo"),
    deleted: false,
  };
}
