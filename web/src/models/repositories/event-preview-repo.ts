// Server-side read of an event for the /e/{id} link preview (title, cover, date, place). It asks api/common the way a
// visitor without a session does, so a draft, hidden or removed event is null and the address is a real 404.
import { env } from "@/config/env";
import { missingFor, readAsVisitor, type CallerHeaders } from "./visitor-read";

/** The parts of an event a link preview reads. */
export interface EventPreview {
  title: string;
  description?: string;
  cover_url?: string | null;
  starts_at: string;
  timezone?: string;
  online?: boolean;
  venue?: { name?: string; city?: string; country?: string } | null;
  host?: { username?: string; display_name?: string } | null;
  status?: string;
}

const EVENT_ID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const MOCK_ID = /^[\w.-]{1,64}$/;

/** Whether an address segment can be an event: an id, or in TEST_MODE the mock's ids. */
export const isEventId = (id: string): boolean =>
  env.testMode ? MOCK_ID.test(id) : EVENT_ID.test(id);

export const eventPreviewRepo = {
  /** GET /v1/events/{id} as a reader with no session; null for anything but a 200. */
  async get(id: string, caller: CallerHeaders): Promise<EventPreview | null> {
    if (!isEventId(id)) return null;
    const body = await readAsVisitor<EventPreview>(
      `/events/${encodeURIComponent(id)}`,
      caller,
    );
    return body?.title ? body : null;
  },

  /** True when the address cannot be an event or the API answers 404 for it, to a visitor and to the caller. */
  async missing(id: string, caller: CallerHeaders): Promise<boolean> {
    if (!isEventId(id)) return true;
    return missingFor(`/events/${encodeURIComponent(id)}`, caller);
  },
};
