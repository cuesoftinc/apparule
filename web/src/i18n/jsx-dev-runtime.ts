import { Fragment, jsxDEV as reactJsxDEV } from "react/jsx-dev-runtime";
import { translateMarked } from "./marker";

export type { JSX } from "react/jsx-dev-runtime";
export { Fragment };

function localise<P>(props: P): P {
  const source = props as Record<string, unknown>;
  let out: Record<string, unknown> | null = null;
  for (const key in source) {
    const value = source[key];
    let next = value;
    if (typeof value === "string") next = translateMarked(value);
    else if (key === "children" && Array.isArray(value))
      next = value.map((child) => translateMarked(child));
    if (next !== value) (out ??= { ...source })[key] = next;
  }
  return (out ?? props) as P;
}

export const jsxDEV: typeof reactJsxDEV = (type, props, ...rest) =>
  reactJsxDEV(type, localise(props), ...rest);
