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

  it("opens in the language its address names, keeps it, and follows a pick in the address", async () => {
    window.localStorage.setItem("apparule.lang", "pt");
    window.history.replaceState(null, "", "/privacy?lang=ar");
    try {
      render(
        <I18nProvider>
          <Probe />
        </I18nProvider>,
      );
      await waitFor(() =>
        expect(screen.getByTestId("state")).toHaveTextContent("ar/rtl"),
      );
      expect(window.localStorage.getItem("apparule.lang")).toBe("ar");

      await act(async () => screen.getByText("fr").click());
      expect(window.location.search).toBe("?lang=fr");
      expect(screen.getByTestId("state")).toHaveTextContent("fr/ltr");
    } finally {
      window.history.replaceState(null, "", "/");
    }
  });
});

describe("data is never translated", () => {
  const NAMES = [
    "constructor",
    "__proto__",
    "toString",
    "hasOwnProperty",
    "Home",
    "Explore",
  ];

  it("t returns an object-prototype name or an unknown text unchanged", async () => {
    const texts = [
      "constructor",
      "__proto__",
      "toString",
      "hasOwnProperty",
      "valueOf",
      "not a sentence the catalog holds",
    ];
    function Probe() {
      const t = useT();
      return (
        <output data-testid="out">
          {JSON.stringify(texts.map((x) => t(x)))}
        </output>
      );
    }
    window.localStorage.setItem("apparule.lang", "ar");
    render(
      <I18nProvider>
        <Probe />
      </I18nProvider>,
    );
    expect(JSON.parse(screen.getByTestId("out").textContent ?? "[]")).toEqual(
      texts,
    );
  });

  it("a row shows a display name as it was given, even one the catalog holds", async () => {
    window.localStorage.setItem("apparule.lang", "ar");
    const { SettingsRow } =
      await import("@/components/dashboard/settings/SettingsRow");
    render(
      <I18nProvider>
        <>
          {NAMES.map((name) => (
            <SettingsRow key={name} title={name} subtitle={name} value={name} />
          ))}
        </>
      </I18nProvider>,
    );
    await waitFor(() => expect(document.documentElement.dir).toBe("rtl"));
    for (const name of NAMES) {
      expect(screen.getAllByText(name).length).toBe(3);
    }
  });
});
