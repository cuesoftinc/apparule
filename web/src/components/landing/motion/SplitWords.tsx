import { Fragment } from "react";
import { tNow } from "@/i18n/marker";

// A heading's words, each in a clipping mask (`.ln-w`) around the word that
// slides up (`i`). The text content is the heading's own text, words joined
// by plain spaces. Pure markup: the surrounding reveal's state drives it.
export function SplitWords({ text }: { text: string }) {
  const words = tNow(text).split(" ");
  return (
    <>
      {words.map((word, index) => (
        <Fragment key={index}>
          {index > 0 ? " " : null}
          <span className="ln-w">
            <i style={{ "--ln-w": index } as React.CSSProperties}>{word}</i>
          </span>
        </Fragment>
      ))}
    </>
  );
}
