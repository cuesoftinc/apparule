// One toast host for the whole app (ruling 2: Report then Block ends with the
// toast, as a direct Block does). A page that mounts its own shell, such as
// the /p/{id} permalink, defers to the root host, so "You blocked @x" stays on
// screen after the page leaves for the dashboard.
import { describe, expect, it, vi } from "vitest";
import {
  isValidElement,
  useState,
  type ReactElement,
  type ReactNode,
} from "react";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

vi.mock("next/font/google", () => ({
  Plus_Jakarta_Sans: () => ({ variable: "jakarta" }),
  Space_Grotesk: () => ({ variable: "grotesk" }),
  IBM_Plex_Sans_Arabic: () => ({ variable: "plex-arabic" }),
}));

import RootLayout from "@/app/layout";
import { ToastProvider, useToasts } from "./toast-context";

function BlockAndLeave({ onLeave }: { onLeave: () => void }) {
  const { showToast } = useToasts();
  return (
    <button
      type="button"
      onClick={() => {
        showToast({ message: "You blocked @kente.house" });
        onLeave();
      }}
    >
      Block
    </button>
  );
}

/** The permalink mounts its own shell and toast host; the dashboard has another. */
function Routes() {
  const [route, setRoute] = useState<"permalink" | "dashboard">("permalink");
  // The keys make each route its own tree, as two layouts are.
  return route === "permalink" ? (
    <ToastProvider key="permalink">
      <BlockAndLeave onLeave={() => setRoute("dashboard")} />
    </ToastProvider>
  ) : (
    <ToastProvider key="dashboard">
      <p>Dashboard</p>
    </ToastProvider>
  );
}

function contains(node: ReactNode, type: unknown): boolean {
  if (Array.isArray(node)) return node.some((n) => contains(n, type));
  if (!isValidElement(node)) return false;
  const el = node as ReactElement<{ children?: ReactNode }>;
  return el.type === type || contains(el.props.children, type);
}

describe("the app's toast host", () => {
  it("keeps a toast shown just before a route change", async () => {
    render(
      <ToastProvider>
        <Routes />
      </ToastProvider>,
    );
    await userEvent.click(screen.getByRole("button", { name: "Block" }));
    expect(screen.getByText("Dashboard")).toBeInTheDocument();
    expect(screen.getByText("You blocked @kente.house")).toBeInTheDocument();
  });

  it("is mounted by the root layout around every route", () => {
    const tree = RootLayout({ children: <p>page</p> });
    expect(contains(tree, ToastProvider)).toBe(true);
  });
});
