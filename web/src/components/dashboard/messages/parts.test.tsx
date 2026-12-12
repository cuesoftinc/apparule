// Messages parts: the age labels of rows and the day of a divider.
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { Face, dayLabel, formatInboxAge } from "./parts";

const NOW = new Date("2026-12-06T12:00:00");
const ago = (minutes: number) =>
  new Date(NOW.getTime() - minutes * 60_000).toISOString();

describe("formatInboxAge", () => {
  it.each([
    [0, "now"],
    [2, "2m"],
    [14, "14m"],
    [60, "1h"],
    [180, "3h"],
    [60 * 24, "1d"],
    [60 * 24 * 3, "3d"],
    [60 * 24 * 14, "2w"],
  ])("%i minutes ago reads %s", (minutes, label) => {
    expect(formatInboxAge(ago(minutes), NOW)).toBe(label);
  });

  it("a month or more reads a date", () => {
    expect(formatInboxAge(ago(60 * 24 * 90), NOW)).toMatch(/\d+ \w{3}/);
  });
});

describe("dayLabel", () => {
  it("reads Today, Yesterday, then the date", () => {
    expect(dayLabel(ago(30), NOW)).toBe("Today");
    expect(dayLabel(ago(60 * 24), NOW)).toBe("Yesterday");
    expect(dayLabel(ago(60 * 24 * 5), NOW)).toMatch(/\d+ \w{3}/);
  });
});

describe("Face", () => {
  it("falls back to the default silhouette without a photo", () => {
    const { container } = render(<Face name="Nneka Obi" size={56} />);
    expect(container.querySelector("[data-default-avatar]")).not.toBeNull();
  });
});
