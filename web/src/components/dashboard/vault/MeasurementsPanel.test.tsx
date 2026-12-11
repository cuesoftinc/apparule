import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import type { ReactElement } from "react";
import { Check, CircleAlert } from "@/components/icons";
import type { Measurement } from "@/models";
import {
  MeasurementsPanel,
  type MeasurementsPanelProps,
} from "./MeasurementsPanel";

const m = (
  name: string,
  value_cm: number,
  confidence: number | null,
): Measurement => ({
  id: name,
  session_id: "s",
  name,
  value_cm,
  source: "pipeline",
  confidence,
});

function setup(over: Partial<MeasurementsPanelProps> = {}) {
  const props: MeasurementsPanelProps = {
    template: "women",
    onTemplateChange: vi.fn(),
    system: "imperial",
    onSystemChange: vi.fn(),
    values: new Map([
      ["shoulder", m("shoulder", 38.1, 0.9)],
      ["bust_span", m("bust_span", 17.8, 0.5)],
    ]),
    confidence: { lowCount: 0 },
    onRowClick: vi.fn(),
    canSave: false,
    saving: false,
    onSave: vi.fn(),
    ...over,
  };
  render(<MeasurementsPanel {...props} />);
  return props;
}

const markup = (icon: ReactElement) => {
  const { container, unmount } = render(icon);
  const html = container.innerHTML.replace(/ class="[^"]*"/, "");
  unmount();
  return html;
};

const glyphSvg = () =>
  screen
    .getByTestId("confidence-glyph")
    .innerHTML.replace(/ class="[^"]*"/, "");

describe("MeasurementsPanel", () => {
  it("says the measurements are estimates", () => {
    setup();
    expect(screen.getByTestId("accuracy-disclaimer")).toBeInTheDocument();
  });

  it("lists the women's fields with values, dashes for what is missing", () => {
    setup();
    const grid = screen.getByTestId("vault-grid");
    expect(grid.querySelectorAll("li")).toHaveLength(18);
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "15.0 in",
    );
    expect(screen.getByTestId("measure-row-bust")).toHaveTextContent("—");
    expect(screen.getByTestId("measure-row-bust_span")).toHaveTextContent(
      "7.0 in",
    );
  });

  it("a low-confidence row carries the dot and says to verify it", () => {
    setup();
    expect(screen.getAllByTestId("low-confidence")).toHaveLength(1);
    expect(screen.getByTestId("measure-row-bust_span")).toHaveAccessibleName(
      "Bust span 7.0 in, verify with a tape, view history",
    );
  });

  it("the confidence banner reads High Confidence with the accuracy", () => {
    setup();
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "High Confidence",
    );
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "Most fields are within 0.6 in.",
    );
  });

  it("verify counts read in the singular and plural", () => {
    setup({ confidence: { lowCount: 1 } });
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "1 Field to Verify",
    );
  });

  it("many to verify; the accuracy follows the unit", () => {
    setup({ confidence: { lowCount: 3 } });
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "3 Fields to Verify",
    );
  });

  it.each([1, 3])(
    "%i fields to verify show the alert glyph on the tight tint",
    (lowCount) => {
      setup({ confidence: { lowCount } });
      const glyph = screen.getByTestId("confidence-glyph");
      expect(glyph).toHaveAttribute("data-glyph", "alert");
      expect(glyphSvg()).toBe(markup(<CircleAlert size={18} />));
      expect(glyph).toHaveClass("bg-tight-tint", "text-tight");
    },
  );

  it("high confidence shows the check on the green tint", () => {
    setup();
    const glyph = screen.getByTestId("confidence-glyph");
    expect(glyph).toHaveAttribute("data-glyph", "check");
    expect(glyphSvg()).toBe(markup(<Check size={18} />));
    expect(glyph).toHaveClass("bg-fits-tint", "text-success");
  });

  it("tape values carry no confidence banner", () => {
    setup({ confidence: null });
    expect(screen.queryByTestId("confidence-summary")).toBeNull();
  });

  it("metric accuracy and values read in cm", () => {
    setup({ system: "metric" });
    expect(screen.getByTestId("measure-row-shoulder")).toHaveTextContent(
      "38.1 cm",
    );
    expect(screen.getByTestId("confidence-summary")).toHaveTextContent(
      "within 1.5 cm",
    );
  });

  it("the Women, Men and unit switches call back and show what is pressed", () => {
    const props = setup();
    expect(screen.getByRole("button", { name: "Women" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Men" }));
    expect(props.onTemplateChange).toHaveBeenCalledWith("men");
    expect(screen.getByRole("button", { name: "Inches" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Centimetres" }));
    expect(props.onSystemChange).toHaveBeenCalledWith("metric");
  });

  it("the men's set lists the men's fields", () => {
    setup({ template: "men", values: new Map() });
    expect(
      screen.getByTestId("vault-grid").querySelectorAll("li"),
    ).toHaveLength(14);
    expect(screen.getByTestId("measure-row-chest")).toBeInTheDocument();
  });

  it("Save to Vault is off until there is something to save", () => {
    const { onSave } = setup();
    expect(screen.getByTestId("save-to-vault")).toBeDisabled();
    expect(onSave).not.toHaveBeenCalled();
  });

  it("Save to Vault saves when a scan is waiting", () => {
    const props = setup({ canSave: true });
    fireEvent.click(screen.getByTestId("save-to-vault"));
    expect(props.onSave).toHaveBeenCalled();
  });

  it("a row opens the history; the column title has no back arrow", () => {
    const props = setup();
    fireEvent.click(screen.getByTestId("measure-row-shoulder"));
    expect(props.onRowClick).toHaveBeenCalled();
    expect(
      screen.getByRole("heading", { level: 2, name: "Your Measurements" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Back" })).toBeNull();
  });

  it("carries the privacy line and the rights links", () => {
    setup();
    expect(
      screen.getByText(
        /Your measurements are private\. Only a designer you send a request to/,
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Download My Data" }),
    ).toHaveAttribute("href", "/dashboard/settings/account");
    expect(screen.getByRole("link", { name: "Delete All" })).toHaveAttribute(
      "href",
      "/dashboard/settings/account",
    );
    // Help is the page's (its header from 744, the phone header under it),
    // not the panel's: VaultView.test reads it there
    expect(screen.queryByRole("link", { name: "Help" })).toBeNull();
  });
});
