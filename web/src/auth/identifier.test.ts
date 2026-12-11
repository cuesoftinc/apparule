import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import {
  DIAL_CODES,
  identifierKind,
  regionFromLanguages,
  resolveIdentifier,
} from "./identifier";

const on = (region: string | null) => ({ region, phoneEnabled: true });

describe("identifierKind", () => {
  it.each([
    ["grace@example.com", "email"],
    ["  grace@example.com ", "email"],
    ["grace@", "email"],
    ["+234 801 234 5678", "phone"],
    ["08012345678", "phone"],
    ["(202) 555-0143", "phone"],
    ["202-555-0143", "phone"],
    ["0801 234", "phone"],
    ["0801 23", "unknown"],
    ["hello", "unknown"],
    ["0801 abc 4567", "unknown"],
    ["", "empty"],
    ["   ", "empty"],
  ])("reads %j as %s", (typed, kind) => {
    expect(identifierKind(typed)).toBe(kind);
  });
});

describe("resolveIdentifier", () => {
  it("keeps an email as typed, trimmed", () => {
    expect(resolveIdentifier(" Grace@Example.com ", on("NG"))).toEqual({
      ok: true,
      kind: "email",
      value: "Grace@Example.com",
    });
  });

  it("refuses a broken email and anything that is neither", () => {
    expect(resolveIdentifier("grace@nowhere", on("NG"))).toEqual({
      ok: false,
      problem: "email",
    });
    for (const typed of ["", "hello", "123"]) {
      expect(resolveIdentifier(typed, on("NG"))).toEqual({
        ok: false,
        problem: "enter",
      });
    }
  });

  it("writes a number with its plus as E.164", () => {
    expect(resolveIdentifier("+234 (801) 234-5678", on(null))).toEqual({
      ok: true,
      kind: "phone",
      value: "+2348012345678",
    });
    expect(resolveIdentifier("00 44 7911 123456", on(null))).toEqual({
      ok: true,
      kind: "phone",
      value: "+447911123456",
    });
  });

  it.each([
    ["NG", "0801 234 5678", "+2348012345678"],
    ["GB", "07911 123456", "+447911123456"],
    ["US", "(202) 555-0143", "+12025550143"],
    ["US", "1 202 555 0143", "+12025550143"],
    ["CA", "416 555 0132", "+14165550132"],
    ["FR", "06 12 34 56 78", "+33612345678"],
    ["IT", "02 1234 5678", "+390212345678"],
    ["ng", "08012345678", "+2348012345678"],
  ])("reads a local number in %s: %s", (region, typed, e164) => {
    expect(resolveIdentifier(typed, on(region))).toEqual({
      ok: true,
      kind: "phone",
      value: e164,
    });
  });

  it("asks for the country code when the region is unknown", () => {
    expect(resolveIdentifier("0801 234 5678", on(null))).toEqual({
      ok: false,
      problem: "phone",
    });
    expect(resolveIdentifier("0801 234 5678", on("ZZ"))).toEqual({
      ok: false,
      problem: "phone",
    });
  });

  it("refuses a number longer than E.164 allows", () => {
    expect(resolveIdentifier("+1234567890123456", on(null))).toEqual({
      ok: false,
      problem: "phone",
    });
  });

  it("takes an email only where texted codes are off", () => {
    expect(
      resolveIdentifier("+2348012345678", {
        region: "NG",
        phoneEnabled: false,
      }),
    ).toEqual({ ok: false, problem: "email" });
  });
});

describe("regionFromLanguages", () => {
  it("takes the first language that names a country", () => {
    expect(regionFromLanguages(["en", "fr-CA", "de-DE"])).toBe("CA");
    expect(regionFromLanguages(["en-NG"])).toBe("NG");
  });

  it("is null when no language names one or the tag is unreadable", () => {
    expect(regionFromLanguages(["en", "fr"])).toBeNull();
    expect(regionFromLanguages(["not a tag"])).toBeNull();
    expect(regionFromLanguages([])).toBeNull();
  });
});

describe("DIAL_CODES", () => {
  it("is the table the phone app carries", () => {
    const dart = readFileSync(
      resolve(
        process.cwd(),
        "../mobile/flutter/lib/src/features/auth/domain/dial_codes.dart",
      ),
      "utf8",
    );
    const fromDart = Object.fromEntries(
      [...dart.matchAll(/'([A-Z]{2})': '(\d+)'/g)].map((m) => [m[1], m[2]]),
    );
    expect(Object.keys(fromDart).length).toBeGreaterThan(200);
    expect(DIAL_CODES).toEqual(fromDart);
  });
});
