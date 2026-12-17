import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";
import testingLibrary from "eslint-plugin-testing-library";

const eslintConfig = defineConfig([
  ...nextVitals,
  ...nextTs,
  // Override default ignores of eslint-config-next.
  globalIgnores([
    // Default ignores of eslint-config-next:
    ".next/**",
    "out/**",
    "build/**",
    "next-env.d.ts",
  ]),
  {
    // Import boundaries (org web standard §8 + MVC): the legacy quarantine
    // (web-implementation.md §1/§8: live paths carry zero dead code —
    // src/legacy is import-forbidden outside itself) plus the org-wide
    // package bans. Mirrored by the CI-runnable `npm run check:boundaries`
    // grep gate.
    files: ["src/**/*.{ts,tsx}"],
    ignores: ["src/legacy/**"],
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: ["@mui/*", "@emotion/*"],
              message:
                "Styled component kits are banned (web-implementation.md component-reuse policy); build from the token layer.",
            },
            {
              group: ["dayjs", "moment"],
              message:
                "date-fns is the canonical date library: use @/lib/format helpers.",
            },
            {
              group: ["**/legacy/**", "**/legacy", "@/legacy/**", "@/legacy"],
              message:
                "src/legacy is quarantined — live paths must not import legacy code (web-implementation.md legacy policy).",
            },
          ],
        },
      ],
    },
  },
  // Testing Library lint (org web standard): the flat/react preset, scoped
  // to the co-located unit/component tests.
  {
    files: ["src/**/*.test.{ts,tsx}"],
    ...testingLibrary.configs["flat/react"],
    rules: {
      ...testingLibrary.configs["flat/react"].rules,
      // The component-reuse policy (web-implementation.md) builds all visual
      // components bespoke from the token layer — their tests assert
      // non-semantic structure (SVG geometry, token classes) that has no
      // role/label to query, so container/node access is the intended
      // pattern, not a smell.
      "testing-library/no-container": "off",
      "testing-library/no-node-access": "off",
    },
  },
  // A hand-written matchMedia mock goes stale when jsdom changes (31.3 moved the MediaQueryList listener methods onto the prototype):
  // tests build theirs from src/test-support/match-media.ts.
  {
    files: ["src/**/*.test.{ts,tsx}"],
    rules: {
      "no-restricted-syntax": [
        "error",
        {
          selector:
            "AssignmentExpression[left.property.name='matchMedia'][right.type!='CallExpression'][right.type!='Identifier']",
          message:
            "Assign window.matchMedia from matchMediaStub or matchMediaWith (src/test-support/match-media.ts), not a hand-written function.",
        },
        {
          selector:
            "CallExpression[callee.property.name='stubGlobal'][arguments.0.value='matchMedia'][arguments.1.type!='CallExpression']",
          message:
            "Stub matchMedia with matchMediaStub or matchMediaWith (src/test-support/match-media.ts), not a hand-written function.",
        },
      ],
    },
  },
]);

export default eslintConfig;
