import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { I18nProvider } from "./I18nProvider";
import { N_ } from "./marker";

const TABS = [{ key: "a", label: N_("Following", "feedTabFollowing") }];

function Probe({ label, data }: { label: string; data: string }) {
  return (
    <div>
      <span data-testid="label">{label}</span>
      <span data-testid="data">{data}</span>
      <button aria-label={label} />
    </div>
  );
}

function Screen() {
  return <Probe label={TABS[0].label} data="Maison Bisi" />;
}

describe("marked constants are looked up at render", () => {
  it("shows the catalog text for a marked label and leaves data alone", async () => {
    window.localStorage.setItem("apparule.lang", "fr");
    render(
      <I18nProvider initial="fr" initialPicked="fr">
        <Screen />
      </I18nProvider>,
    );
    await screen.findByTestId("label");
    await new Promise((r) => setTimeout(r, 50));
    expect(screen.getByTestId("label").textContent).toBe("Abonnements");
    expect(screen.getByTestId("data").textContent).toBe("Maison Bisi");
    expect(screen.getByRole("button").getAttribute("aria-label")).toBe(
      "Abonnements",
    );
  });
});
