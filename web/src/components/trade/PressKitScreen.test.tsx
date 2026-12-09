// The press kit screen: an owner edits, a reader reads, and a hidden kit says so.
import { render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { PressKitScreen } from "./PressKitScreen";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));

const hooks = vi.hoisted(() => ({ usePressKit: vi.fn() }));
vi.mock("@/controllers/use-trade", () => hooks);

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

beforeEach(() => vi.clearAllMocks());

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
});
