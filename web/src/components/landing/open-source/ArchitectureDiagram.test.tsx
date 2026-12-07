// The architecture map without WebGL: the same services and connections as plain lists.
import { describe, expect, it } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { GROUPS, LINKS, NODES, nodeById } from "./architecture/services";

describe("ArchitectureDiagram without WebGL", () => {
  it("lists every group, every service with its role and every connection", async () => {
    render(<ArchitectureDiagram />);
    const root = screen.getByTestId("architecture-diagram");
    await waitFor(() =>
      expect(root).toHaveAttribute("data-status", "unavailable"),
    );
    for (const group of GROUPS)
      expect(
        screen.getByRole("heading", { name: group.label }),
      ).toBeInTheDocument();
    for (const node of NODES) {
      const item = root.querySelector(
        `[data-node="${node.id}"]`,
      ) as HTMLElement;
      expect(item).not.toBeNull();
      expect(within(item).getByText(node.role)).toBeInTheDocument();
      expect(item).toHaveTextContent(node.label);
      const icons = [...item.querySelectorAll("img")].map((i) =>
        i.getAttribute("src"),
      );
      expect(icons).toEqual([
        `/landing/architecture/icons/${node.icon}.svg`,
        `/landing/architecture/icons/${node.icon}-dark.svg`,
      ]);
    }
    const links = within(
      screen.getByRole("list", { name: "Connections" }),
    ).getAllByRole("listitem");
    expect(links).toHaveLength(LINKS.length);
    expect(links[0]).toHaveTextContent(
      `${nodeById(LINKS[0].from).label} → ${nodeById(LINKS[0].to).label}`,
    );
  });

  it("explains the colours of the light", async () => {
    render(<ArchitectureDiagram />);
    await screen.findByRole("heading", { name: "Workers" });
    const legend = screen.getByRole("list", { name: "Legend" });
    for (const kind of ["Request", "Kafka event", "Data"])
      expect(within(legend).getByText(kind)).toBeInTheDocument();
  });
});
