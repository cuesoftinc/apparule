// The press kit screen: an owner edits, a reader reads, and a hidden kit says so.
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { PressKitScreen } from "./PressKitScreen";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));

const hooks = vi.hoisted(() => ({ usePressKit: vi.fn() }));
vi.mock("@/controllers/use-trade", () => hooks);
const dl = vi.hoisted(() => ({ one: vi.fn(), all: vi.fn() }));
vi.mock("@/controllers/use-kit-downloads", () => ({
  useKitDownloads: () => ({ busy: null, failed: false, ...dl }),
}));
const roles = vi.hoisted(() => ({ isPress: false }));
vi.mock("@/controllers/use-roles", () => ({ useRoles: () => roles }));

const base = {
  reload: vi.fn(),
  busy: false,
  failure: null,
  save: vi.fn(),
  addImage: vi.fn(),
  removeImage: vi.fn(),
};
const kit = {
  id: "k1",
  published: true,
  bio: "Ankara and aso oke, cut to measure.",
  contact: null,
  contact_held: true,
  images: [{ id: "i1", caption: "Look one", url: "/demo/outfit-w00.jpg" }],
  can_edit: false,
};

beforeEach(() => {
  vi.clearAllMocks();
  roles.isPress = false;
});

describe("PressKitScreen", () => {
  it("reads a kit to a visitor: the biography, the pictures and a held contact", () => {
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: kit },
      kit,
    });
    render(
      <PressKitScreen target={{ kind: "designer", username: "zainab" }} />,
    );
    expect(hooks.usePressKit).toHaveBeenCalledWith({
      kind: "designer",
      username: "zainab",
    });
    expect(screen.getByTestId("kit-reader")).toHaveTextContent(
      "Ankara and aso oke",
    );
    expect(screen.getByAltText("Look one")).toBeInTheDocument();
    expect(screen.getByText("Contacts show to verified press")).toBeTruthy();
  });

  it("shows verified press the contact", () => {
    const open = {
      ...kit,
      contact: { name: "Ada", email: "ada@kit.test", phone: "" },
      contact_held: false,
    };
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: open },
      kit: open,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(screen.getByTestId("kit-contact")).toHaveTextContent("ada@kit.test");
  });

  it("gives the owner the editor", () => {
    const own = { ...kit, can_edit: true };
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: own },
      kit: own,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(screen.queryByTestId("kit-reader")).toBeNull();
    expect(screen.getByRole("button", { name: "Save" })).toBeInTheDocument();
  });

  it("says so when no kit is shown", () => {
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "denied", reason: "not_found" },
      kit: null,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e9" }} />);
    expect(screen.getByText("There is no press kit yet")).toBeInTheDocument();
  });

  const pages = [
    { id: "p1", caption: "Page one", url: "/demo/outfit-w00.jpg" },
  ];

  it("gives verified press the lookbook and a Download button per file and for all", () => {
    const open = { ...kit, lookbook: pages, downloadable: true };
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: open },
      kit: open,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(screen.getByTestId("kit-lookbook")).toHaveTextContent("Lookbook");
    expect(screen.getByAltText("Page one")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Download All" }));
    expect(dl.all).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByRole("button", { name: "Download Look one" }));
    expect(dl.one).toHaveBeenCalledWith("i1");
    fireEvent.click(screen.getByRole("button", { name: "Download Page one" }));
    expect(dl.one).toHaveBeenCalledWith("p1");
  });

  it("offers an unverified press account no download, only the line", () => {
    roles.isPress = true;
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: { ...kit, downloadable: false } },
      kit: { ...kit, downloadable: false },
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(screen.queryByRole("button", { name: /Download/ })).toBeNull();
    expect(screen.getByTestId("kit-downloads-locked")).toHaveTextContent(
      "Downloads open once staff verify your press account",
    );
  });

  it("says nothing about downloads to a visitor who is not press", () => {
    hooks.usePressKit.mockReturnValue({
      ...base,
      state: { status: "ready", data: kit },
      kit,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(screen.queryByRole("button", { name: /Download/ })).toBeNull();
    expect(screen.queryByTestId("kit-downloads-locked")).toBeNull();
    expect(screen.queryByTestId("kit-lookbook")).toBeNull();
  });

  it("lets the owner add a lookbook page through the same upload path", async () => {
    const own = { ...kit, can_edit: true, lookbook: pages };
    const addImage = vi.fn().mockResolvedValue(true);
    hooks.usePressKit.mockReturnValue({
      ...base,
      addImage,
      state: { status: "ready", data: own },
      kit: own,
    });
    render(<PressKitScreen target={{ kind: "event", id: "e1" }} />);
    expect(
      screen.getByRole("button", { name: "Add Lookbook Page" }),
    ).toBeInTheDocument();
    const file = new File(["x"], "page.png", { type: "image/png" });
    fireEvent.change(screen.getByTestId("kit-lookbook-input"), {
      target: { files: [file] },
    });
    await waitFor(() =>
      expect(addImage).toHaveBeenCalledWith(file, "", "lookbook"),
    );
    fireEvent.change(screen.getByTestId("kit-image-input"), {
      target: { files: [file] },
    });
    await waitFor(() => expect(addImage).toHaveBeenLastCalledWith(file, ""));
  });
});
