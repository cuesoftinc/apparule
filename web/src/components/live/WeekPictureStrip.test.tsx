// The week's picture strip (R55): four 3:4 thumbnails under the caption in
// strip order, a click opens them full screen, with stepping, counter, Close.
import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { FashionWeekPicture } from "@/models/entities/live";
import { WeekPictureStrip } from "./WeekPictureStrip";

const pictures: FashionWeekPicture[] = [
  { kind: "runway", url: "/landing/fashion-weeks/lagos-fashion-week.webp" },
  {
    kind: "front_row",
    url: "/landing/fashion-weeks/nigeria-fashion-week.webp",
  },
  { kind: "pit", url: "/landing/fashion-weeks/edo-carnival.webp" },
  { kind: "backstage", url: "/landing/fashion-weeks/accra-fashion-week.webp" },
];

const show = (list: FashionWeekPicture[] | undefined = pictures) =>
  render(<WeekPictureStrip pictures={list} weekName="Lagos Fashion Week" />);

describe("WeekPictureStrip", () => {

  it("draws only the slots the week has, and nothing without any", () => {
    show([pictures[0]!, pictures[3]!]);
    expect(
      within(screen.getByTestId("week-picture-strip")).getAllByRole("button"),
    ).toHaveLength(2);
  });

  it("draws nothing for none", () => {
    const { container } = show([]);
    expect(container.innerHTML).toBe("");
    const { container: bare } = render(
      <WeekPictureStrip pictures={undefined} weekName="Lagos Fashion Week" />,
    );
    expect(bare.innerHTML).toBe("");
  });

  it("a click opens the one clicked full screen, with a counter", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Front Row" }));
    const viewer = screen.getByTestId("week-picture-viewer");
    expect(within(viewer).getByText("2 of 4")).toBeTruthy();
    expect(within(viewer).getByRole("img", { name: "Front Row" })).toBeTruthy();
  });

  it("Next and Previous wrap around, arrow keys step, Close and Escape leave", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "Backstage" }));
    const viewer = () => screen.getByTestId("week-picture-viewer");
    await userEvent.click(
      within(viewer()).getByRole("button", { name: "Next Picture" }),
    );
    expect(within(viewer()).getByText("1 of 4")).toBeTruthy();
    await userEvent.click(
      within(viewer()).getByRole("button", { name: "Previous Picture" }),
    );
    expect(within(viewer()).getByText("4 of 4")).toBeTruthy();
    await userEvent.keyboard("{ArrowLeft}");
    expect(within(viewer()).getByText("3 of 4")).toBeTruthy();
    await userEvent.keyboard("{ArrowRight}");
    expect(within(viewer()).getByText("4 of 4")).toBeTruthy();
    await userEvent.click(
      within(viewer()).getByRole("button", { name: "Close" }),
    );
    expect(screen.queryByTestId("week-picture-viewer")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "The Runway" }));
    expect(screen.getByTestId("week-picture-viewer")).toBeTruthy();
    await userEvent.keyboard("{Escape}");
    expect(screen.queryByTestId("week-picture-viewer")).toBeNull();
  });
});
