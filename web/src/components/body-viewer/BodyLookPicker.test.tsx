import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
import { BodyLookPicker } from "./BodyLookPicker";
import {
  HAIR_STYLES,
  SKIN_TONES,
  WRAP_COLOURS,
  HAIR_COLOURS,
} from "./bodyLook";

const LOOK = {
  hair: "fade",
  hair_colour: "brown",
  skin_tone: "deep",
  skin_tone_chosen: true,
};

describe("BodyLookPicker", () => {
  it("offers the 14 styles, 8 hair colours and 8 skin tones the API builds", () => {
    render(<BodyLookPicker look={LOOK} onChange={vi.fn()} />);
    expect(HAIR_STYLES).toHaveLength(14);
    for (const h of HAIR_STYLES) {
      expect(screen.getByRole("button", { name: h.label })).toBeInTheDocument();
    }
    expect(
      within(screen.getByRole("group", { name: "Hair colour" })).getAllByRole(
        "button",
      ),
    ).toHaveLength(HAIR_COLOURS.length);
    expect(
      within(screen.getByRole("group", { name: "Skin tone" })).getAllByRole(
        "button",
      ),
    ).toHaveLength(SKIN_TONES.length);
  });

  it("marks what the body wears and reports each choice", () => {
    const onChange = vi.fn();
    render(<BodyLookPicker look={LOOK} onChange={onChange} />);
    expect(screen.getByRole("button", { name: "Fade" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(screen.getByRole("button", { name: "Deep" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Locs" }));
    fireEvent.click(screen.getByRole("button", { name: "Auburn" }));
    fireEvent.click(screen.getByRole("button", { name: "Ebony" }));
    expect(onChange.mock.calls).toEqual([
      [{ hair: "locs" }],
      [{ hair_colour: "auburn" }],
      [{ skin_tone: "ebony" }],
    ]);
  });

  it("asks for the skin tone until one is chosen, and marks none", () => {
    render(
      <BodyLookPicker
        look={{ ...LOOK, skin_tone_chosen: false }}
        onChange={vi.fn()}
      />,
    );
    expect(screen.getByTestId("skin-ask")).toBeInTheDocument();
    for (const t of SKIN_TONES) {
      expect(screen.getByRole("button", { name: t.label })).toHaveAttribute(
        "aria-pressed",
        "false",
      );
    }
  });

  it("colours a hijab or head wrap with fabrics, and a bald head with nothing", () => {
    const { rerender } = render(
      <BodyLookPicker
        look={{ ...LOOK, hair: "hijab", hair_colour: "navy" }}
        onChange={vi.fn()}
      />,
    );
    const group = screen.getByRole("group", { name: "Fabric" });
    expect(within(group).getAllByRole("button")).toHaveLength(
      WRAP_COLOURS.length,
    );
    expect(within(group).getByRole("button", { name: "Navy" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    rerender(
      <BodyLookPicker look={{ ...LOOK, hair: "bald" }} onChange={vi.fn()} />,
    );
    expect(
      screen.queryByRole("group", { name: /colour|fabric/i }),
    ).not.toBeInTheDocument();
  });

  it("says it is building the body while a choice is saved", () => {
    render(<BodyLookPicker look={LOOK} onChange={vi.fn()} busy />);
    expect(screen.getByTestId("body-look-status")).toHaveTextContent(
      "Building your body",
    );
    expect(screen.getByTestId("body-look")).toHaveAttribute(
      "aria-busy",
      "true",
    );
  });
});
