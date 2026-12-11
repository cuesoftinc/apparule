// The JSX runtime for the whole app (tsconfig `jsxImportSource`): React's own,
// plus catalog text for marked constants (N_) that a screen renders as a child
// or a prop. Only a string that was marked is looked up; data is untouched.
import {
  Fragment,
  jsx as reactJsx,
  jsxs as reactJsxs,
} from "react/jsx-runtime";
import { NON_TEXT_PROPS, translateMarked } from "./marker";

export type { JSX } from "react/jsx-runtime";
export { Fragment };

function localise<P>(props: P): P {
  const source = props as Record<string, unknown>;
  let out: Record<string, unknown> | null = null;
  for (const key in source) {
    const value = source[key];
    let next = value;
    if (typeof value === "string") {
      if (!NON_TEXT_PROPS.test(key)) next = translateMarked(value);
    } else if (key === "children" && Array.isArray(value))
      next = value.map((child) => translateMarked(child));
    if (next !== value) (out ??= { ...source })[key] = next;
  }
  return (out ?? props) as P;
}

export const jsx: typeof reactJsx = (type, props, key) =>
  reactJsx(type, localise(props), key);
export const jsxs: typeof reactJsxs = (type, props, key) =>
  reactJsxs(type, localise(props), key);
