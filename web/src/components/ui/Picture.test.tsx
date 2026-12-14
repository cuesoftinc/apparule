import { fireEvent, render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { Picture } from "./Picture";

const master = "https://storage.example.com/p/0.jpg?X-Goog-Signature=m";
const variants = [
  {
    width: 320,
    height: 400,
    url: "https://storage.example.com/p/0.w320.webp?s=1",
  },
  {
    width: 640,
    height: 800,
    url: "https://storage.example.com/p/0.w640.webp?s=2",
  },
];

describe("Picture", () => {
  it("draws the narrowest copy that covers each width", () => {
    render(
      <Picture
        src={master}
        variants={variants}
        alt="Look"
        width={300}
        height={375}
        sizes="300px"
      />,
    );
    const img = screen.getByAltText("Look");
    const srcset = img.getAttribute("srcset") ?? "";
    expect(srcset).toMatch(/0\.w320\.webp\S* 256w/);
    expect(srcset).toMatch(/0\.w640\.webp\S* 640w/);
  });

  it("falls back to the master when a copy fails to load (a 404)", () => {
    render(
      <Picture
        src={master}
        variants={variants}
        alt="Look"
        width={300}
        height={375}
        sizes="300px"
      />,
    );
    fireEvent.error(screen.getByAltText("Look"));
    const img = screen.getByAltText("Look");
    expect(img.getAttribute("src")).toContain("/p/0.jpg");
    expect(img.getAttribute("srcset") ?? "").not.toContain(".webp");
  });

  it("draws the master when the API offers no copies", () => {
    render(
      <Picture
        src={master}
        alt="Look"
        width={300}
        height={375}
        sizes="300px"
      />,
    );
    expect(screen.getByAltText("Look").getAttribute("src")).toContain(
      "/p/0.jpg",
    );
  });
});
