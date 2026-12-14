import {
  render as rtlRender,
  type RenderOptions,
} from "@testing-library/react";
import type { ReactElement } from "react";
import { ThemeProvider } from "@/design/ThemeProvider";

/** Renders a landing page inside the providers the root layout gives it. */
export function render(ui: ReactElement, options?: RenderOptions) {
  return rtlRender(ui, { wrapper: ThemeProvider, ...options });
}
