import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { MarketingFooter } from "./MarketingFooter";

describe("MarketingFooter (§8.2b marketing, parity canon 2026-07-19)", () => {
  it("renders the four canon link columns", () => {
    render(<MarketingFooter />);
    for (const heading of ["Product", "Docs", "Community", "Legal"]) {
      expect(
        screen.getByRole("heading", { name: heading }),
      ).toBeInTheDocument();
    }
  });

  it("Docs and Community columns hit the verified canonical URLs", () => {
    render(<MarketingFooter />);
    const canon: [string, string][] = [
      ["Docs", "https://cuesoft.gitbook.io/apparule"],
      ["Quickstart", "https://cuesoft.gitbook.io/apparule/setup"],
      // In-product Scalar reference (F0-8) — /docs/api renders the spec.
      ["API reference", "/docs/api"],
      [
        "Self-host guide",
        "https://cuesoft.gitbook.io/apparule/system/deployment",
      ],
      ["GitHub", "https://github.com/cuesoftinc/apparule"],
      ["Discord", "https://discord.gg/CDfZxxrxbb"],
      ["Roadmap", "https://cuesoft.gitbook.io/apparule/product/roadmap"],
      ["CueLABS™", "https://cuelabs.cuesoft.io"],
    ];
    for (const [name, href] of canon) {
      expect(screen.getByRole("link", { name })).toHaveAttribute("href", href);
    }
    expect(screen.queryByText("Contributing")).not.toBeInTheDocument();
    expect(screen.queryByText("Good first issues")).not.toBeInTheDocument();
  });

  it("renders the Legal column and the verbatim legal bar", () => {
    render(<MarketingFooter />);
    expect(screen.getByRole("link", { name: "Privacy" })).toHaveAttribute(
      "href",
      "https://privacy.cuesoft.io/apparule/",
    );
    expect(screen.getByRole("link", { name: "Terms" })).toHaveAttribute(
      "href",
      "https://terms.cuesoft.io/apparule/",
    );
    expect(screen.getByRole("link", { name: "Status" })).toHaveAttribute(
      "href",
      "https://status.cuesoft.io",
    );
    // verbatim: © Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.
    const makerLinks = screen.getAllByRole("link", { name: "Cuesoft Inc." });
    expect(makerLinks).toHaveLength(2);
    for (const link of makerLinks) {
      expect(link).toHaveAttribute("href", "https://cuesoft.io");
    }
    expect(
      screen.getByText(
        (_, el) =>
          el?.tagName === "SPAN" &&
          el.textContent ===
            "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: /Security policy/ }),
    ).toHaveAttribute(
      "href",
      "https://github.com/cuesoftinc/apparule/blob/main/SECURITY.md",
    );
  });

  it("renders the language selector as the designed Select, never a native <select>", () => {
    const { container } = render(<MarketingFooter />);
    const trigger = screen.getByRole("combobox", { name: "Language" });
    expect(trigger).toHaveTextContent("English");
    expect(trigger).toHaveClass("cursor-pointer");
    expect(container.querySelector("select, datalist, option")).toBeNull();
  });

  it("groups Security policy with the language selector in the legal bar's right cluster (Figma 98:1248)", () => {
    render(<MarketingFooter />);
    // Canon layout: © line left · [Security policy · English ▾] right —
    // the security affordance must NOT trail the copyright sentence inline.
    const cluster = screen.getByTestId("legal-bar-utilities");
    expect(cluster).toContainElement(
      screen.getByRole("link", { name: /Security policy/ }),
    );
    expect(cluster).toContainElement(screen.getByLabelText("Language"));
    for (const link of screen.getAllByRole("link", { name: "Cuesoft Inc." })) {
      expect(cluster).not.toContainElement(link);
    }
  });
});
