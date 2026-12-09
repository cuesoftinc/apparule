// Writes src/i18n/messages/<lang>.json from the app's ARB files (the one
// source of interface strings) plus src/i18n/web-only.json. Run from web/.
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

const LANGS = ["en", "fr", "pt", "sw", "ar"];
const arbDir = resolve(process.cwd(), "../mobile/flutter/lib/l10n");
const webOnly = JSON.parse(
  readFileSync(resolve(process.cwd(), "src/i18n/web-only.json"), "utf8"),
);

for (const lang of LANGS) {
  const arb = JSON.parse(
    readFileSync(resolve(arbDir, `app_${lang}.arb`), "utf8"),
  );
  const out = {};
  for (const [key, value] of Object.entries(arb)) {
    if (!key.startsWith("@")) out[key] = value;
  }
  for (const [key, byLang] of Object.entries(webOnly)) out[key] = byLang[lang];
  writeFileSync(
    resolve(process.cwd(), `src/i18n/messages/${lang}.json`),
    `${JSON.stringify(out, null, 2)}\n`,
  );
  console.log(lang, Object.keys(out).length);
}
