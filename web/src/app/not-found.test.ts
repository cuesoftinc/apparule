// A page that does not exist is never indexed, whatever the layout's robots say.
import { describe, expect, it } from "vitest";
import { FALLBACK_METADATA } from "./p/[id]/post-metadata";
import { metadata } from "./not-found";

describe("404 pages", () => {
  it("send noindex", () => {
    expect(metadata.robots).toEqual({ index: false, follow: false });
    expect(FALLBACK_METADATA.robots).toEqual({ index: false, follow: false });
  });
});
