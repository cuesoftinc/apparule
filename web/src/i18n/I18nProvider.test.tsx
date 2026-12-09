// The provider chooses the language, writes <html lang dir> and keeps the pick.
import { beforeEach, describe, expect, it } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import { I18nProvider, useI18n, useT } from "./I18nProvider";

function Probe() {
  const t = useT();
  const { locale, dir, setLocale } = useI18n();
  return (
    <div>
      <p data-testid="home">{t("Home")}</p>
      <p data-testid="state">{`${locale}/${dir}`}</p>
      <button onClick={() => setLocale("ar")}>ar</button>
      <button onClick={() => setLocale("fr")}>fr</button>
      <button onClick={() => setLocale(null)}>device</button>
    </div>
  );
}

beforeEach(() => {
  window.localStorage.removeItem("apparule.lang");
  document.cookie = "apparule_lang=; path=/; max-age=0";
  document.documentElement.lang = "en";
  document.documentElement.dir = "ltr";
});

describe("I18nProvider", () => {
  it("answers in English with no provider", () => {
    render(<Probe />);
    expect(screen.getByTestId("home")).toHaveTextContent("Home");
    expect(screen.getByTestId("state")).toHaveTextContent("en/ltr");
  });

  it("goes right to left in Arabic, then back, and keeps the pick", async () => {
    render(
      <I18nProvider>
        <Probe />
      </I18nProvider>,
    );
    await act(async () => screen.getByText("ar").click());
    await waitFor(() =>
      expect(screen.getByTestId("home")).toHaveTextContent("الرئيسية"),
    );
    expect(document.documentElement.dir).toBe("rtl");
    expect(document.documentElement.lang).toBe("ar");
    expect(screen.getByTestId("state")).toHaveTextContent("ar/rtl");
    expect(window.localStorage.getItem("apparule.lang")).toBe("ar");
    expect(document.cookie).toContain("apparule_lang=ar");

    await act(async () => screen.getByText("fr").click());
    await waitFor(() =>
      expect(screen.getByTestId("home")).toHaveTextContent("Accueil"),
    );
    expect(document.documentElement.dir).toBe("ltr");

    await act(async () => screen.getByText("device").click());
    expect(window.localStorage.getItem("apparule.lang")).toBeNull();
    expect(document.cookie).not.toContain("apparule_lang=ar");
  });

  it("starts from the language kept on this device", async () => {
    window.localStorage.setItem("apparule.lang", "pt");
    render(
      <I18nProvider>
        <Probe />
      </I18nProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("home")).toHaveTextContent("Início"),
    );
    expect(document.documentElement.lang).toBe("pt");
  });
});
