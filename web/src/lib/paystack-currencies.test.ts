// @vitest-environment node
// The currencies Paystack settles are listed in three places: the API's
// PAYSTACK_CURRENCIES default, the web (lib/paystack-currencies.ts) and the
// app (core/ui/payment_box.dart). The checkout fee note shows by that list, so
// the build fails when they differ.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const ROOT = join(__dirname, "../../..");
const read = (p: string) => readFileSync(join(ROOT, p), "utf8");
const codes = (text: string) =>
  [...text.matchAll(/"?'?([A-Z]{3})'?"?/g)].map((m) => m[1]!).sort();

describe("Paystack currency list", () => {
  const api = read("api/common/internal/config/config.go").match(
    /"PAYSTACK_CURRENCIES"\), "([A-Z,]+)"\)/,
  );
  const web = read("web/src/lib/paystack-currencies.ts").match(
    /new Set\(\[([^\]]+)\]\)/,
  );
  const app = read("mobile/flutter/lib/src/core/ui/payment_box.dart").match(
    /_paystackCurrencies =\s*'([A-Z,]+)'/,
  );

  it("is found in all three places", () => {
    expect(api && web && app).toBeTruthy();
  });

  it("is the same in the web and the app as in the API default", () => {
    const want = api![1]!.split(",").sort();
    expect(codes(web![1]!)).toEqual(want);
    expect(codes(app![1]!)).toEqual(want);
  });
});
