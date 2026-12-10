// The mock store is one module singleton of the one server every worker shares. A spec file that reseeds it and then reads the seeded narrative holds this lock for the whole file, so a file that edits the store (a published look, a follow) never runs against it half way through.
import {
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test, type APIRequestContext } from "@playwright/test";

const LOCK = path.join(
  tmpdir(),
  `apparule-mock-store-${process.env.PW_PORT ?? 3311}.lock`,
);
const WAIT_MS = 15 * 60_000;

// A holder that is gone, or is this worker itself after an earlier file, no longer holds it. A lock with no pid yet is one being taken this instant.
function holderAlive(): boolean {
  try {
    const pid = Number(readFileSync(path.join(LOCK, "pid"), "utf8"));
    if (!Number.isInteger(pid) || pid <= 0) throw new Error("no pid");
    if (pid === process.pid) return false;
    process.kill(pid, 0);
    return true;
  } catch {
    try {
      return Date.now() - statSync(LOCK).mtimeMs < 10_000;
    } catch {
      return false;
    }
  }
}

async function acquire() {
  const until = Date.now() + WAIT_MS;
  for (;;) {
    try {
      mkdirSync(LOCK);
      writeFileSync(path.join(LOCK, "pid"), String(process.pid));
      return;
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
      if (!holderAlive()) rmSync(LOCK, { recursive: true, force: true });
      else if (Date.now() > until)
        throw new Error("mock store lock wait ran out");
      await new Promise((done) => setTimeout(done, 200));
    }
  }
}

/** Call at the top of a spec file that reseeds the mock store. */
export function holdMockStore() {
  test.beforeAll(async () => {
    test.setTimeout(WAIT_MS + 60_000);
    await acquire();
  });
  test.afterAll(() => {
    rmSync(LOCK, { recursive: true, force: true });
  });
}

/**
 * Holds the store for one test and reseeds it, for a test that reads a seeded
 * account other files edit (the default persona made a designer). Returns
 * the release.
 */
export async function takeMockStore(request: APIRequestContext) {
  await acquire();
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) {
    rmSync(LOCK, { recursive: true, force: true });
    throw new Error("mock store reset failed");
  }
  return () => rmSync(LOCK, { recursive: true, force: true });
}
