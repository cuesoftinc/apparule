import { describe, expect, it } from "vitest";
import { GET as aasa } from "./.well-known/apple-app-site-association/route";

describe("universal links", () => {
  it("lists every shared path", async () => {
    const body = await aasa().json();
    const paths = body.applinks.details[0].components.map(
      (c: { "/": string }) => c["/"],
    );
    expect(paths).toEqual(["/p/*", "/reels/*", "/u/*", "/stories/*", "/e/*"]);
  });
});
