import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import {
  ALL_CAPABILITIES,
  type Capabilities,
} from "@/models/entities/capabilities";
import { CreateMenu } from "./CreateMenu";

function setup(designer: boolean, capabilities?: Capabilities) {
  const anchor = document.createElement("button");
  document.body.append(anchor);
  const onChoose = vi.fn();
  const onClose = vi.fn();
  const menu = (
    <CreateMenu
      anchor={anchor}
      open
      designer={designer}
      onChoose={onChoose}
      onClose={onClose}
    />
  );
  render(
    capabilities ? (
      <CapabilitiesProvider initial={capabilities}>{menu}</CapabilitiesProvider>
    ) : (
      menu
    ),
  );
  return { onChoose, onClose };
}

describe("CreateMenu", () => {
  it("shows Story, Look, Reel, Sketch to 3D, Host an Event and Go Live to a designer", () => {
    setup(true);
    expect(
      screen.getAllByRole("menuitem").map((item) => item.textContent),
    ).toEqual([
      "Story",
      "Look",
      "Reel",
      "Sketch to 3D",
      "Host an Event",
      "Go Live",
    ]);
  });

  it("leaves out Go Live where the deployment runs no live channel", () => {
    setup(true, { ...ALL_CAPABILITIES, live: false });
    expect(
      screen.getAllByRole("menuitem").map((item) => item.textContent),
    ).toEqual(["Story", "Look", "Reel", "Sketch to 3D", "Host an Event"]);
  });

  it("shows one row to a buyer", () => {
    setup(false);
    expect(screen.getAllByRole("menuitem")).toHaveLength(1);
    expect(screen.getByRole("menuitem", { name: "Story" })).toBeInTheDocument();
  });

  it("leaves out Reel where the deployment runs no transcoder", () => {
    setup(true, { ...ALL_CAPABILITIES, reels: false, uploads_video: false });
    expect(
      screen.getAllByRole("menuitem").map((item) => item.textContent),
    ).toEqual(["Story", "Look", "Sketch to 3D", "Host an Event", "Go Live"]);
  });

  it("says so, with no rows, where nothing can be uploaded", () => {
    setup(true, {
      ...ALL_CAPABILITIES,
      uploads_images: false,
      uploads_video: false,
      reels: false,
      live: false,
      ads_media: false,
    });
    expect(screen.queryAllByRole("menuitem")).toHaveLength(0);
    expect(screen.getByTestId("create-unavailable")).toHaveTextContent(
      "Photo uploads aren’t available on this site yet",
    );
  });

  it("shows a buyer no row where nothing can be uploaded", () => {
    setup(false, { ...ALL_CAPABILITIES, uploads_images: false });
    expect(screen.queryAllByRole("menuitem")).toHaveLength(0);
    expect(screen.getByTestId("create-unavailable")).toBeInTheDocument();
  });

  it("a choice is reported", async () => {
    const { onChoose } = setup(true);
    await userEvent.click(screen.getByRole("menuitem", { name: "Reel" }));
    expect(onChoose).toHaveBeenCalledWith("reel");
  });

  it("arrow keys move between rows", async () => {
    setup(true);
    const items = screen.getAllByRole("menuitem");
    items[0]!.focus();
    fireEvent.keyDown(items[0]!, { key: "ArrowDown" });
    expect(items[1]).toHaveFocus();
    fireEvent.keyDown(items[1]!, { key: "ArrowUp" });
    fireEvent.keyDown(items[0]!, { key: "ArrowUp" });
    expect(items[5]).toHaveFocus();
  });

  it("Escape closes it", async () => {
    const { onClose } = setup(true);
    await userEvent.keyboard("{Escape}");
    expect(onClose).toHaveBeenCalled();
  });

  it("shows Story, Host an Event and Go Live to an organiser who is not a designer", () => {
    const anchor = document.createElement("button");
    document.body.append(anchor);
    render(
      <CreateMenu
        anchor={anchor}
        open
        designer={false}
        organiser
        onChoose={vi.fn()}
        onClose={vi.fn()}
      />,
    );
    expect(
      screen.getAllByRole("menuitem").map((item) => item.textContent),
    ).toEqual(["Story", "Host an Event", "Go Live"]);
  });
});
