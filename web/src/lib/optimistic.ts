// Optimistic actions: apply the change at once, send the final desired state
// in the background, reconcile with the latest answer, roll back on failure.
import { useSyncExternalStore } from "react";

/** One in-flight intent chain per key; taps made meanwhile coalesce into it. */
interface Entry<S, W, R> {
  key: string;
  confirmed: S;
  confirmedWire: W;
  desired: W;
  spec: Intent<S, W, R>;
  done: Promise<void>;
}

export interface Intent<S, W, R = void> {
  /** Names the thing acted on, e.g. `like:<post id>`. */
  key: string;
  /** The wire value wanted now: the explicit target state, never a toggle. */
  desired: W;
  /** The state on screen before the first tap of a chain. */
  read: () => S;
  wireOf: (state: S) => W;
  /** The screen state that follows from a confirmed state and a wanted value. */
  project: (confirmed: S, desired: W) => S;
  apply: (state: S) => void;
  send: (desired: W) => Promise<R>;
  /** Folds the answer of the latest send into the screen state. */
  reconcile?: (result: R, projected: S) => S;
  /** The error the caller sees after the rollback. */
  failure?: () => Error;
}

const chains = new Map<string, Entry<never, never, never>>();

/** True while a send for this key is out or waiting on a newer tap. */
export function isBusy(key: string): boolean {
  return chains.has(key);
}

async function drain<S, W, R>(entry: Entry<S, W, R>): Promise<void> {
  try {
    while (!Object.is(entry.desired, entry.confirmedWire)) {
      const target = entry.desired;
      const spec = entry.spec;
      let result: R;
      try {
        result = await spec.send(target);
      } catch (error) {
        entry.spec.apply(entry.confirmed);
        throw entry.spec.failure?.() ?? error;
      }
      const projected = spec.project(entry.confirmed, target);
      entry.confirmedWire = target;
      if (Object.is(entry.desired, target)) {
        const final = spec.reconcile
          ? spec.reconcile(result, projected)
          : projected;
        entry.confirmed = final;
        spec.apply(final);
      } else {
        entry.confirmed = projected;
      }
    }
  } finally {
    chains.delete(entry.key);
  }
}

/**
 * Applies the wanted state synchronously and sends it in the background. A
 * tap made while a send is out only moves the wanted state; when the send
 * lands, the final wanted state goes out (nothing when it already matches).
 * A stale answer never overwrites a newer local tap. A failure restores the
 * last confirmed state and rejects every caller of the chain.
 */
export function runIntent<S, W, R = void>(
  spec: Intent<S, W, R>,
): Promise<void> {
  const running = chains.get(spec.key) as unknown as Entry<S, W, R> | undefined;
  if (running) {
    running.desired = spec.desired;
    running.spec = spec;
    spec.apply(spec.project(running.confirmed, spec.desired));
    return running.done;
  }
  const confirmed = spec.read();
  const entry: Entry<S, W, R> = {
    key: spec.key,
    confirmed,
    confirmedWire: spec.wireOf(confirmed),
    desired: spec.desired,
    spec,
    done: Promise.resolve(),
  };
  chains.set(spec.key, entry as unknown as Entry<never, never, never>);
  spec.apply(spec.project(confirmed, spec.desired));
  entry.done = drain(entry);
  return entry.done;
}

/** Local values of items shown on several screens, keyed by item id. */
export interface ItemStore<P extends object> {
  get: (id: string) => P | undefined;
  /** Local change: always written. */
  patch: (id: string, change: Partial<P>) => void;
  /** Server values: written only where no local send is out. */
  seed: (id: string, values: Partial<P>) => void;
  reset: () => void;
  subscribe: (listener: () => void) => () => void;
  snapshot: () => ReadonlyMap<string, P>;
}

export function createItemStore<P extends object>(): ItemStore<P> {
  let items = new Map<string, P>();
  const listeners = new Set<() => void>();
  const emit = () => {
    listeners.forEach((l) => l());
  };
  const write = (id: string, change: Partial<P>): boolean => {
    const before = items.get(id);
    const keys = Object.keys(change) as (keyof P)[];
    if (before && keys.every((k) => Object.is(before[k], (change as P)[k]))) {
      return false;
    }
    items = new Map(items).set(id, { ...before, ...change } as P);
    return true;
  };
  return {
    get: (id) => items.get(id),
    patch: (id, change) => {
      if (write(id, change)) emit();
    },
    seed: (id, values) => {
      const change: Partial<P> = {};
      for (const key of Object.keys(values) as (keyof P)[]) {
        if (values[key] !== undefined) change[key] = values[key];
      }
      if (write(id, change)) emit();
    },
    reset: () => {
      items = new Map();
      emit();
    },
    subscribe: (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    snapshot: () => items,
  };
}

/** Re-renders the caller whenever the store changes; returns its current items. */
export function useStoreItems<P extends object>(
  store: ItemStore<P>,
): ReadonlyMap<string, P> {
  return useSyncExternalStore(store.subscribe, store.snapshot, store.snapshot);
}

// Likes, saves and reposts of a post or Reel: one local copy per item id.

export type EngagementFacet = "like" | "save" | "repost";

export interface Engagement {
  liked?: boolean;
  like_count?: number;
  saved?: boolean;
  save_count?: number;
  reposted?: boolean;
  repost_count?: number;
}

const FIELDS = {
  like: { flag: "liked", count: "like_count" },
  save: { flag: "saved", count: "save_count" },
  repost: { flag: "reposted", count: "repost_count" },
} as const;

export const engagementStore = createItemStore<Engagement>();

/** The item as it should show: server fields under the local ones. */
export function withEngagement<T extends { id: string } & Engagement>(
  item: T,
  items: ReadonlyMap<string, Engagement> = engagementStore.snapshot(),
): T {
  const local = items.get(item.id);
  return local ? { ...item, ...local } : item;
}

/** Records what a fetch returned for these items, except where a send is out. */
export function seedEngagement(items: ({ id: string } & Engagement)[]): void {
  for (const item of items) {
    const values: Engagement = {};
    for (const facet of Object.keys(FIELDS) as EngagementFacet[]) {
      if (isBusy(`${facet}:${item.id}`)) continue;
      const { flag, count } = FIELDS[facet];
      values[flag] = item[flag];
      values[count] = item[count];
    }
    engagementStore.seed(item.id, values);
  }
}

interface Counted {
  on: boolean;
  count: number;
}

/**
 * Sets one facet of an item to `on` at once on every screen showing it, and
 * sends `on` in the background. `send` may answer the server's count.
 */
export function setEngagement(
  facet: EngagementFacet,
  item: { id: string } & Engagement,
  on: boolean,
  send: (on: boolean) => Promise<number | void>,
  failure?: () => Error,
): Promise<void> {
  const { flag, count } = FIELDS[facet];
  return runIntent<Counted, boolean, number | void>({
    key: `${facet}:${item.id}`,
    desired: on,
    read: () => {
      const shown = withEngagement(item);
      return { on: Boolean(shown[flag]), count: shown[count] ?? 0 };
    },
    wireOf: (state) => state.on,
    project: (confirmed, want) =>
      want === confirmed.on
        ? confirmed
        : { on: want, count: Math.max(0, confirmed.count + (want ? 1 : -1)) },
    apply: (state) =>
      engagementStore.patch(item.id, {
        [flag]: state.on,
        [count]: state.count,
      } as Engagement),
    send,
    reconcile: (result, projected) =>
      typeof result === "number" ? { ...projected, count: result } : projected,
    failure,
  });
}

// Follows: one local copy per username.

export interface FollowFields {
  viewer_follows?: boolean;
  followers_count?: number;
}

export const followStore = createItemStore<FollowFields>();

export function withFollow<T extends { username: string } & FollowFields>(
  row: T,
  items: ReadonlyMap<string, FollowFields> = followStore.snapshot(),
): T {
  const local = items.get(row.username);
  return local ? { ...row, ...local } : row;
}

/** Records what a fetch returned for these accounts, except where a send is out. */
export function seedFollows(
  rows: ({ username: string } & FollowFields)[],
): void {
  for (const row of rows) {
    if (isBusy(`follow:${row.username}`)) continue;
    followStore.seed(row.username, {
      viewer_follows: row.viewer_follows,
      followers_count: row.followers_count,
    });
  }
}

interface Followed {
  on: boolean;
  count: number | undefined;
}

/** Sets the follow of `username` to `on` at once on every screen showing it. */
export function setFollow(
  username: string,
  shown: FollowFields,
  on: boolean,
  send: (on: boolean) => Promise<unknown>,
  failure?: () => Error,
): Promise<void> {
  return runIntent<Followed, boolean>({
    key: `follow:${username}`,
    desired: on,
    read: () => {
      const local = followStore.get(username);
      return {
        on: Boolean(local?.viewer_follows ?? shown.viewer_follows),
        count: local?.followers_count ?? shown.followers_count,
      };
    },
    wireOf: (state) => state.on,
    project: (confirmed, want) =>
      want === confirmed.on
        ? confirmed
        : {
            on: want,
            count:
              confirmed.count === undefined
                ? undefined
                : Math.max(0, confirmed.count + (want ? 1 : -1)),
          },
    apply: (state) =>
      followStore.patch(username, {
        viewer_follows: state.on,
        ...(state.count === undefined ? {} : { followers_count: state.count }),
      }),
    send: async (want) => {
      await send(want);
    },
    failure,
  });
}

// Not interested: a post the viewer hid, one local flag per post id, shared by
// the feed, Explore and Reels so it leaves every list at once.

export interface HiddenFields {
  hidden: boolean;
}

export const hiddenStore = createItemStore<HiddenFields>();

/** The posts the viewer said Not interested in, from this session's local state. */
export function hiddenIds(
  items: ReadonlyMap<string, HiddenFields> = hiddenStore.snapshot(),
): ReadonlySet<string> {
  const out = new Set<string>();
  items.forEach((v, id) => {
    if (v.hidden) out.add(id);
  });
  return out;
}

/** Hides (`on`) or brings back a post at once, then sends the wanted state; Undo is the same call with `on` false. */
export function setNotInterested(
  postId: string,
  on: boolean,
  send: (on: boolean) => Promise<unknown>,
  failure?: () => Error,
): Promise<void> {
  return runIntent<boolean, boolean>({
    key: `not-interested:${postId}`,
    desired: on,
    read: () => hiddenStore.get(postId)?.hidden === true,
    wireOf: (state) => state,
    project: (_confirmed, want) => want,
    apply: (state) => hiddenStore.patch(postId, { hidden: state }),
    send: async (want) => {
      await send(want);
    },
    failure,
  });
}
