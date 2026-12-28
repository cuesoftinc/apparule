import { connect } from "node:net";
import type { Logger } from "./log";

// Direct VPC egress through Cloud NAT can hold a new instance's first connections for a minute or more: a dropped
// SYN is resent after 1, 3, 7, 15, 31 s, and an unanswered connect holds one of the instance's NAT ports for about 30 s.
export const PROBE_TIMEOUT_MS = 1_000;
export const PROBE_BACKOFF_MS = [500, 1_000, 2_000, 4_000] as const;
export const NETWORK_BUDGET_MS = 150_000;
// ioredis's 10 s covers the retransmit at 7 s that its former 5 s ended first.
export const CONNECT_TIMEOUT_MS = 10_000;

/** The longest one command may take, its wait for a connection and its retries included. */
export const COMMAND_TIMEOUT_MS = 5_000;

/** How often the subscriber is asked whether its connection still lives. */
export const HEARTBEAT_MS = 30_000;

/** The wait after the n-th failed attempt (n from 1); the last value from then on. */
export const backoffMs = (n: number): number =>
  PROBE_BACKOFF_MS[Math.min(Math.max(n, 1), PROBE_BACKOFF_MS.length) - 1];

const NETWORK_CODES = new Set([
  "ETIMEDOUT",
  "ECONNREFUSED",
  "ECONNRESET",
  "EHOSTUNREACH",
  "ENETUNREACH",
  "EAI_AGAIN",
  "EPIPE",
]);

/** A lost or unanswered connect, as opposed to a refusal by Redis itself (a bad password, a missing permission). */
export const isNetworkError = (err: Error & { code?: string }): boolean =>
  NETWORK_CODES.has(err.code ?? "") || err.message === "Connection is closed.";

export type Probe = (
  host: string,
  port: number,
  timeoutMs: number,
) => Promise<void>;

/** One TCP connect, closed at once; rejects on an error or when `timeoutMs` passes unanswered. */
export const tcpProbe: Probe = (host, port, timeoutMs) =>
  new Promise((resolve, reject) => {
    const socket = connect({ host, port });
    const done = (err?: Error) => {
      socket.destroy();
      if (err) reject(err);
      else resolve();
    };
    socket.setTimeout(timeoutMs, () =>
      done(new Error(`connect timed out after ${timeoutMs} ms`)),
    );
    socket.once("connect", () => done());
    socket.once("error", done);
  });

export interface WaitOptions {
  log: Logger;
  probe?: Probe;
  sleep?: (ms: number) => Promise<void>;
  now?: () => number;
  budgetMs?: number;
  signal?: AbortSignal;
}

const pause = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));

/**
 * Probes `host:port` one connect at a time, waiting out a backoff after each
 * failure, until one answers or the budget ends. False lets the client's own
 * connect run (and fail with its own error). Answering late is expected on a
 * cold start and logs at info; only an exhausted budget warns.
 */
export const waitForNetwork = async (
  target: { host: string; port: number },
  opts: WaitOptions,
): Promise<boolean> => {
  const { log, signal } = opts;
  const probe = opts.probe ?? tcpProbe;
  const sleep = opts.sleep ?? pause;
  const now = opts.now ?? Date.now;
  const started = now();
  const deadline = started + (opts.budgetMs ?? NETWORK_BUDGET_MS);
  const fields = (probes: number) => ({
    probes,
    waited_s: Math.round((now() - started) / 100) / 10,
  });
  let probes = 0;
  let failures = 0;
  while (!signal?.aborted) {
    probes += 1;
    try {
      await probe(
        target.host,
        target.port,
        Math.max(Math.min(PROBE_TIMEOUT_MS, deadline - now()), 1),
      );
      log.info("redis network ready", fields(probes));
      return true;
    } catch {
      failures += 1;
    }
    const wait = backoffMs(failures);
    if (now() + wait >= deadline) break;
    await sleep(wait);
  }
  if (!signal?.aborted)
    log.warn("redis network still unreachable", fields(probes));
  return false;
};
