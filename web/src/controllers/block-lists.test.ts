// The post-block step on the lists the server already filters: Explore's
// Runways rail, Explore's Designers results, the feed's Suggested Designers
// and the people list re-read on every block and unblock, so the blocked
// person leaves at once instead of staying until the page reloads.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import type { LiveHome, Recipient, UserSummary } from "@/models";

const home = vi.fn();
const suggested = vi.fn();
const search = vi.fn();
const recipients = vi.fn();
const feed = vi.fn();

vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: { home: () => home() },
}));
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: {
    suggested: () => suggested(),
    search: (q: string) => search(q),
  },
}));
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: { recipients: (q: string) => recipients(q) },
}));
vi.mock("@/models/repositories/feed-repo", () => ({
  feedRepo: {
    feed: (...a: unknown[]) => feed(...a),
    explore: (...a: unknown[]) => feed(...a),
  },
}));
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { follow: vi.fn(), unfollow: vi.fn() },
}));

import { announceBlockChange } from "./block-events";
import { useExplore } from "./use-explore";
import { useLiveBoard } from "./use-live-board";
import { useRecipients } from "./use-recipients";
import { useSuggestions } from "./use-suggestions";

const BLOCKED = "kente.house";
const server = { blocked: new Set<string>() };

function person(username: string): UserSummary {
  return {
    username,
    display_name: username,
    avatar_url: null,
    verified: false,
    viewer_follows: false,
  } as unknown as UserSummary;
}

function stream(id: string, host: string) {
  return { id, host: person(host), title: id };
}

const shown = <T>(items: T[], name: (t: T) => string) =>
  items.filter((t) => !server.blocked.has(name(t)));

beforeEach(() => {
  server.blocked.clear();
  home.mockImplementation(async (): Promise<LiveHome> => {
    const now = [stream("s1", BLOCKED), stream("s2", "adire.lab")];
    const upcoming = [stream("u1", BLOCKED)];
    const replays = [{ id: "r1", host: person(BLOCKED) }];
    const host = (s: { host: UserSummary }) => s.host.username;
    return {
      now: shown(now, host),
      upcoming: shown(upcoming, host),
      replays: shown(replays, host),
    } as unknown as LiveHome;
  });
  const people = async () => ({
    items: shown([person(BLOCKED), person("adire.lab")], (p) => p.username),
    next_cursor: null,
  });
  suggested.mockImplementation(people);
  search.mockImplementation(people);
  recipients.mockImplementation(async () => ({
    items: shown(
      [person(BLOCKED), person("adire.lab")] as unknown as Recipient[],
      (p) => (p as unknown as UserSummary).username,
    ),
    next_cursor: null,
  }));
  feed.mockResolvedValue({ items: [], next_cursor: null });
});

async function block() {
  server.blocked.add(BLOCKED);
  act(() => announceBlockChange({ username: BLOCKED, blocked: true }));
}

async function unblock() {
  server.blocked.delete(BLOCKED);
  act(() => announceBlockChange({ username: BLOCKED, blocked: false }));
}

describe("lists the server filters re-read on a block", () => {
  it("Explore's Runways rail drops the blocked host's live, upcoming and replay tiles", async () => {
    const { result } = renderHook(() => useLiveBoard());
    await waitFor(() => expect(result.current.tiles).toHaveLength(4));
    await block();
    await waitFor(() =>
      expect(
        result.current.tiles.map((t) =>
          t.kind === "replay" ? t.reel.id : t.stream.id,
        ),
      ).toEqual(["s2"]),
    );
    await unblock();
    await waitFor(() => expect(result.current.tiles).toHaveLength(4));
  });

  it("the feed's Suggested Designers drops the blocked designer", async () => {
    const { result } = renderHook(() => useSuggestions());
    await waitFor(() =>
      expect(result.current.rows.map((r) => r.username)).toContain(BLOCKED),
    );
    await block();
    await waitFor(() =>
      expect(result.current.rows.map((r) => r.username)).toEqual(["adire.lab"]),
    );
    await unblock();
    await waitFor(() =>
      expect(result.current.rows.map((r) => r.username)).toContain(BLOCKED),
    );
  });

  it("Explore's Designers results drop the blocked designer", async () => {
    const { result } = renderHook(() => useExplore());
    act(() => result.current.submit("kente"));
    await waitFor(() =>
      expect(result.current.designers.map((r) => r.username)).toContain(
        BLOCKED,
      ),
    );
    await block();
    await waitFor(() =>
      expect(result.current.designers.map((r) => r.username)).toEqual([
        "adire.lab",
      ]),
    );
  });

  it("the people list drops the blocked person", async () => {
    const { result } = renderHook(() => useRecipients("", true));
    await waitFor(() =>
      expect(
        result.current.items.map((r) => (r as unknown as UserSummary).username),
      ).toContain(BLOCKED),
    );
    await block();
    await waitFor(() =>
      expect(
        result.current.items.map((r) => (r as unknown as UserSummary).username),
      ).toEqual(["adire.lab"]),
    );
  });
});
