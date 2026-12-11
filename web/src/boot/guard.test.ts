// @vitest-environment node
import { describe, expect, it, vi } from "vitest";

import { serverEnv } from "@/config/env";

import { bootGuard } from "./guard.mjs";

const good = () => ({
  ...serverEnv(),
  apiUrl: "http://common.test",
  trustedProxyHops: 1,
  clientAddressSecret: "0123456789abcdef0123456789abcdef",
  originProofSecret: "edge-secret-0123456789",
});

const run = async (
  settings: ReturnType<typeof good>,
  verdict: "verified" | "rejected" | "unknown" = "verified",
) => {
  const written: Array<[string, string]> = [];
  const check = vi.fn(async () => verdict);
  const refusals = await bootGuard({
    settings,
    check,
    write: (severity: string, message: string) => {
      written.push([severity, message]);
    },
  });
  return { refusals, written, check };
};

describe("the address signing guard run before the server", () => {
  it("refuses to start, logging one error for each missing setting", async () => {
    const { refusals, written, check } = await run({
      ...good(),
      trustedProxyHops: 0,
      clientAddressSecret: "too-short",
    });
    expect(refusals).toHaveLength(1);
    expect(refusals[0]).toMatch(/^refusing to start: /);
    expect(written.map(([severity]) => severity)).toEqual(["ERROR", "ERROR"]);
    expect(written[0][1]).toMatch(/^TRUSTED_PROXY_HOPS /);
    expect(written[1][1]).toMatch(/^CLIENT_ADDRESS_SECRET /);
    expect(check).not.toHaveBeenCalled();
  });

  it("refuses for a missing secret alone", async () => {
    const { refusals } = await run({ ...good(), clientAddressSecret: "" });
    expect(refusals[0]).toMatch(/CLIENT_ADDRESS_SECRET/);
  });

  it("refuses for a missing hop count alone", async () => {
    const { refusals } = await run({ ...good(), trustedProxyHops: 0 });
    expect(refusals[0]).toMatch(/TRUSTED_PROXY_HOPS/);
  });

  it("starts with one warning when the origin proof secret is unset", async () => {
    const { refusals, written, check } = await run({
      ...good(),
      originProofSecret: "",
    });
    expect(refusals).toEqual([]);
    expect(written.map(([severity]) => severity)).toEqual(["WARNING"]);
    expect(written[0][1]).toMatch(/^ORIGIN_PROOF_SECRET is unset/);
    expect(check).toHaveBeenCalledTimes(1);
  });

  it("starts silently when all are set and common accepts the secret", async () => {
    const { refusals, written, check } = await run(good());
    expect(refusals).toEqual([]);
    expect(written).toEqual([]);
    expect(check).toHaveBeenCalledWith(
      "http://common.test",
      "0123456789abcdef0123456789abcdef",
    );
  });

  it("refuses when common does not accept the secret", async () => {
    const { refusals } = await run(good(), "rejected");
    expect(refusals[0]).toMatch(
      /^refusing to start: common does not accept CLIENT_ADDRESS_SECRET/,
    );
  });

  it("starts with a warning when common has no such route yet", async () => {
    const { refusals, written } = await run(good(), "unknown");
    expect(refusals).toEqual([]);
    expect(written.map(([severity]) => severity)).toEqual(["WARNING"]);
    expect(written[0][1]).toMatch(/did not say/);
  });
});
