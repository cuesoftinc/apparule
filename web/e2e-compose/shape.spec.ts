// The divergence comparator reads what it should and fails on what it should; no browser or stack.
import { expect, test } from "@playwright/test";
import { shapeDiff } from "./shape";

test("equal shapes with different values agree", () => {
  expect(
    shapeDiff(
      { id: "a", n: 1, tags: ["x"], nested: { ok: true } },
      { id: "b", n: 2, tags: ["y", "z"], nested: { ok: false } },
    ),
  ).toEqual([]);
});

test("a key on one side only is named with its path", () => {
  expect(shapeDiff({ a: 1, b: 2 }, { a: 1, c: 3 })).toEqual([
    "$.b: only on the mock",
    "$.c: only on the stack",
  ]);
  expect(shapeDiff({ o: { p: 1 } }, { o: {} })).toEqual([
    "$.o.p: only on the mock",
  ]);
});

test("a type change is named", () => {
  expect(shapeDiff({ a: 1 }, { a: "1" })).toEqual([
    "$.a: mock number, stack string",
  ]);
  expect(shapeDiff({ a: [] }, { a: {} })).toEqual([
    "$.a: mock array, stack object",
  ]);
});

test("a null matches anything, an empty array reads as nothing", () => {
  expect(shapeDiff({ a: null, b: [] }, { a: "x", b: [{ c: 1 }] })).toEqual([]);
  expect(shapeDiff({ a: "x" }, { a: null })).toEqual([]);
});

test("arrays are read by their first item", () => {
  expect(shapeDiff({ l: [{ a: 1 }] }, { l: [{ a: 1, b: 2 }] })).toEqual([
    "$.l[].b: only on the stack",
  ]);
});

test("an ignored path is skipped", () => {
  expect(shapeDiff({ a: 1 }, { a: 1, url: "x" }, "$", ["$.url"])).toEqual([]);
});
