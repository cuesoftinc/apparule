import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { BrandMark, BrandWordmark } from "./BrandWordmark";
import { A_PATH, LETTERS_PATH, RING_PATH } from "./brandArt";

const brandSvg = (file: string) =>
  readFileSync(path.join(__dirname, "../../../public/brand", file), "utf8");
const pathsOf = (svg: string) =>
  [...svg.matchAll(/<path d="([^"]+)"/g)].map((m) => m[1]);

describe("BrandWordmark (Story logo)", () => {
  it("draws the same ring, a and lettering as public/brand/wordmark-light.svg", () => {
    expect(pathsOf(brandSvg("wordmark-light.svg"))).toEqual([
      RING_PATH,
      A_PATH,
      LETTERS_PATH,
    ]);
  });

  it("the mark alone matches public/brand/mark.svg", () => {
    expect(pathsOf(brandSvg("mark.svg"))).toEqual([RING_PATH, A_PATH]);
  });

  it("is one named image: the wordmark carries three filled paths", () => {
    const { container } = render(<BrandWordmark className="h-7 w-auto" />);
    const logo = screen.getByRole("img", { name: "Apparule" });
    expect(logo).toHaveClass("h-7");
    expect(container.querySelectorAll("path")).toHaveLength(3);
    expect(container.querySelectorAll(".fill-brand-mark")).toHaveLength(2);
    expect(container.querySelectorAll(".fill-brand-ink")).toHaveLength(1);
  });

  it("the mark alone has no lettering and the same accessible name", () => {
    const { container } = render(<BrandMark />);
    expect(screen.getByRole("img", { name: "Apparule" })).toBeInTheDocument();
    expect(container.querySelectorAll("path")).toHaveLength(2);
    expect(container.querySelectorAll(".fill-brand-ink")).toHaveLength(0);
  });
});
