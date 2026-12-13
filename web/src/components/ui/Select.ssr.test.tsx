// @vitest-environment node
// The server HTML of the designed Select, the footer's language control and the
// footer holds no native select, datalist, option or date/time input: Radix
// writes a hidden <select> shim into server HTML, so the trigger is drawn from
// plain parts until the page runs (scripts off, or before hydration).
import { renderToString as serverHtml } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { LanguageSelect } from "./LanguageSelect";
import { MarketingFooter } from "./MarketingFooter";
import { Select } from "./Select";

const NATIVE =
  /<(select|datalist|option)\b|<input[^>]*\btype="(date|time|datetime-local|month|week)"/i;

describe("server HTML draws no native control", () => {
  it("for the Select, with a value, with none and with an error", () => {
    const options = [
      { value: "a", label: "Alpha" },
      { value: "b", label: "Beta" },
    ];
    const filled = serverHtml(
      <Select
        aria-label="Pick"
        options={options}
        value="b"
        onValueChange={() => {}}
      />,
    );
    const blank = serverHtml(
      <Select
        aria-label="Pick"
        options={options}
        value={undefined}
        onValueChange={() => {}}
        placeholder="Choose one"
        error="Pick one"
      />,
    );
    expect(filled).not.toMatch(NATIVE);
    expect(blank).not.toMatch(NATIVE);
    expect(filled).toContain("Beta");
    expect(filled).toContain('aria-haspopup="listbox"');
    expect(blank).toContain("Choose one");
    expect(blank).toContain("Pick one");
  });

  it("for the footer's language control, which shows its one language", () => {
    const language = serverHtml(<LanguageSelect />);
    expect(language).not.toMatch(NATIVE);
    expect(language).toContain("English");
    expect(language).toContain('aria-label="Language"');
  });

  it("for the whole footer", () => {
    const footer = serverHtml(<MarketingFooter />);
    expect(footer).not.toMatch(NATIVE);
    expect(footer).toContain('aria-label="Language"');
  });
});
