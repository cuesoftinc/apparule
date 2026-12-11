// New Message, New Group and Add People: selection rules and every state.
import { expectGlyph } from "@/components/ui/test-glyph";
import { Search, Users } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Recipient } from "@/models";

const recipientsMock = vi.fn();
vi.mock("@/controllers/use-recipients", () => ({
  useRecipients: (...a: unknown[]) => recipientsMock(...a),
}));
const createMock = vi.fn();
const addToMock = vi.fn();
const resetMock = vi.fn();
let status = "idle";
vi.mock("@/controllers/use-create-conversation", () => ({
  GROUP_LIMIT: 32,
  useCreateConversation: () => ({
    status,
    create: createMock,
    addTo: addToMock,
    reset: resetMock,
  }),
}));

import { PeopleDialog, type PeopleDialogProps } from "./PeopleDialog";

const person = (id: string, name: string, designer = false): Recipient => ({
  account: {
    id,
    username: id,
    display_name: name,
    avatar_url: null,
    is_designer: designer,
  },
  city: "Lagos",
  you_follow: true,
});
const PEOPLE = [
  person("tunde", "Tunde Bello"),
  person("kola", "Kola Studio", true),
  person("emeka", "Emeka Eze"),
];

const loaded = (items = PEOPLE) => ({
  items,
  loading: false,
  error: false,
  retry: vi.fn(),
});

function setup(over: Partial<PeopleDialogProps> = {}) {
  const onCreated = vi.fn();
  render(
    <PeopleDialog
      open
      onOpenChange={vi.fn()}
      mode="message"
      onCreated={onCreated}
      {...over}
    />,
  );
  return onCreated;
}

beforeEach(() => {
  status = "idle";
  recipientsMock.mockReset().mockReturnValue(loaded());
  createMock.mockReset().mockResolvedValue({ id: "conv-new" });
  addToMock.mockReset().mockResolvedValue({ id: "g1" });
  resetMock.mockReset();
});

describe("New Message", () => {
  it("lists the people you follow with Create a Group, and Chat waits for a pick", () => {
    setup();
    expect(screen.getByText("New Message")).toBeInTheDocument();
    expect(screen.getByText("People You Follow")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Create a Group" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Chat" })).toBeDisabled();
    expect(screen.getByText("Designer · Lagos")).toBeInTheDocument();
    expect(screen.getByText("@tunde · Lagos")).toBeInTheDocument();
  });

  it("picking replaces the person, shows the chip, and Chat starts the chat", async () => {
    const onCreated = setup();
    await userEvent.click(screen.getByRole("button", { name: /Tunde Bello/ }));
    await userEvent.click(screen.getByRole("button", { name: /Kola Studio/ }));
    expect(screen.getAllByTestId("person-chip")).toHaveLength(1);
    expect(screen.getByTestId("person-chip")).toHaveTextContent("Kola Studio");
    await userEvent.click(screen.getByRole("button", { name: "Chat" }));
    expect(createMock).toHaveBeenCalledWith(["kola"], undefined);
    await vi.waitFor(() =>
      expect(onCreated).toHaveBeenCalledWith({ id: "conv-new" }),
    );
  });

  it("the chip's cross removes the person", async () => {
    setup();
    await userEvent.click(screen.getByRole("button", { name: /Tunde Bello/ }));
    await userEvent.click(
      screen.getByRole("button", { name: "Remove Tunde Bello" }),
    );
    expect(screen.queryByTestId("person-chip")).toBeNull();
  });

  it("Show designers only narrows the list", async () => {
    setup();
    await userEvent.click(
      screen.getByRole("button", { name: "Show designers only" }),
    );
    expect(screen.getByText("Kola Studio")).toBeInTheDocument();
    expect(screen.queryByText("Tunde Bello")).toBeNull();
  });

  it("Loading shows skeleton rows", () => {
    recipientsMock.mockReturnValue({
      items: [],
      loading: true,
      error: false,
      retry: vi.fn(),
    });
    setup();
    expect(screen.getAllByTestId("person-skeleton")).toHaveLength(4);
  });

  it("an empty search says No accounts match", async () => {
    recipientsMock.mockReturnValue(loaded([]));
    setup();
    await userEvent.type(
      screen.getByRole("searchbox", { name: "Search people" }),
      "zz",
    );
    expect(screen.getByText("No accounts match")).toBeInTheDocument();
    expectGlyph(
      screen.getByText("No accounts match").closest("[role=status]")!,
      Search,
    );
  });

  it("Error offers Try Again", async () => {
    const retry = vi.fn();
    recipientsMock.mockReturnValue({
      items: [],
      loading: false,
      error: true,
      retry,
    });
    setup();
    expect(screen.getByText("Couldn’t load results")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(retry).toHaveBeenCalledOnce();
  });

  it("a search shows Results and hides Create a Group", async () => {
    setup();
    await userEvent.type(
      screen.getByRole("searchbox", { name: "Search people" }),
      "tu",
    );
    expect(screen.getByText("Results")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Create a Group" })).toBeNull();
  });
});

describe("New Group", () => {
  async function openGroup() {
    const onCreated = setup();
    await userEvent.click(
      screen.getByRole("button", { name: "Create a Group" }),
    );
    return onCreated;
  }

  it("takes a name and at least two people before Create", async () => {
    const onCreated = await openGroup();
    expect(screen.getByText("New Group")).toBeInTheDocument();
    expect(screen.getByText("Members (1 of 32)")).toBeInTheDocument();
    const create = screen.getByRole("button", { name: "Create" });
    expect(create).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Group Name"), "Atelier Fans");
    await userEvent.click(screen.getByRole("button", { name: /Tunde Bello/ }));
    expect(create).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: /Emeka Eze/ }));
    expect(screen.getByText("Members (3 of 32)")).toBeInTheDocument();
    expect(create).toBeEnabled();
    await userEvent.click(create);
    expect(createMock).toHaveBeenCalledWith(["tunde", "emeka"], "Atelier Fans");
    await vi.waitFor(() => expect(onCreated).toHaveBeenCalled());
  });

  it("people already picked leave the list", async () => {
    await openGroup();
    await userEvent.click(screen.getByRole("button", { name: /Tunde Bello/ }));
    const list = screen.getByRole("list");
    expect(within(list).queryByText("Tunde Bello")).toBeNull();
  });

  it("back returns to New Message", async () => {
    await openGroup();
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(screen.getByText("New Message")).toBeInTheDocument();
  });

  it("with nobody left to add it says No people to add yet", async () => {
    recipientsMock.mockReturnValue(loaded([]));
    await openGroup();
    expect(screen.getByText("No people to add yet")).toBeInTheDocument();
    expectGlyph(
      screen.getByText("No people to add yet").closest("[role=status]")!,
      Users,
    );
  });

  it.each([
    ["working", "Creating your group…"],
    ["limited", "You can only add people you follow"],
    ["failed", "Couldn’t create the group"],
  ])("%s shows its card", (s, text) => {
    status = s;
    setup({ mode: "group" });
    expect(screen.getByText(text)).toBeInTheDocument();
  });
});

describe("Add People", () => {
  it("adds to the group and hides people already in it", async () => {
    const onCreated = setup({ mode: "add", groupId: "g1", current: ["tunde"] });
    expect(
      screen.getByRole("heading", { name: "Add People" }),
    ).toBeInTheDocument();
    expect(screen.queryByText("Tunde Bello")).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: /Kola Studio/ }));
    await userEvent.click(screen.getByRole("button", { name: "Add" }));
    expect(addToMock).toHaveBeenCalledWith("g1", ["kola"]);
    await vi.waitFor(() => expect(onCreated).toHaveBeenCalled());
  });
});
