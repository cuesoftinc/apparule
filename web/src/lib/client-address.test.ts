// @vitest-environment node

import { describe, expect, it } from "vitest";
import {
  callerAddress,
  clientAddressHeader,
  signClientAddress,
} from "./client-address";

const SECRET = "0123456789abcdef0123456789abcdef";

describe("client address for api/common", () => {
  it("signs the way api/common checks (shared test vector)", () => {
    expect(
      signClientAddress(SECRET, "203.0.113.50", new Date(1_700_000_000_000)),
    ).toBe(
      "203.0.113.50;1700000000;330417f696de4b6d140c5e79b4a77c7b26aeb4a1a65a0d6679125c764e0c0b09",
    );
  });

  it("reads the address the trusted hops from the right", () => {
    expect(callerAddress("198.51.100.9, 203.0.113.7", 1)).toBe("203.0.113.7");
    expect(callerAddress("198.51.100.9, 203.0.113.7", 2)).toBe("198.51.100.9");
    expect(callerAddress("2001:db8::1", 1)).toBe("2001:db8::1");
  });

  it("has no address when it cannot be read", () => {
    expect(callerAddress(null, 1)).toBeNull();
    expect(callerAddress("203.0.113.7", 0)).toBeNull();
    expect(callerAddress("203.0.113.7", 2)).toBeNull();
    expect(callerAddress("not-an-ip", 1)).toBeNull();
  });

  it("sends nothing without a secret or a readable address", () => {
    expect(clientAddressHeader("203.0.113.7", 1, "")).toBeNull();
    expect(clientAddressHeader(null, 1, SECRET)).toBeNull();
    expect(clientAddressHeader("203.0.113.7", 0, SECRET)).toBeNull();
    expect(clientAddressHeader("203.0.113.7", 1, SECRET)).toMatch(
      /^203\.0\.113\.7;\d+;[0-9a-f]{64}$/,
    );
  });
});
