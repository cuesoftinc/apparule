import { beforeEach, describe, expect, it } from "vitest";
import { composerDraftKey, moveComposerDraft } from "./composer-draft";

describe("moveComposerDraft", () => {
  beforeEach(() => window.localStorage.clear());

  it("moves the draft to the new username", () => {
    window.localStorage.setItem(composerDraftKey("kiki"), "draft");
    moveComposerDraft("kiki", "kiki.studio");
    expect(window.localStorage.getItem(composerDraftKey("kiki.studio"))).toBe(
      "draft",
    );
    expect(window.localStorage.getItem(composerDraftKey("kiki"))).toBeNull();
  });

  it("never overwrites a draft already under the new name", () => {
    window.localStorage.setItem(composerDraftKey("kiki"), "old");
    window.localStorage.setItem(composerDraftKey("kiki.studio"), "newer");
    moveComposerDraft("kiki", "kiki.studio");
    expect(window.localStorage.getItem(composerDraftKey("kiki.studio"))).toBe(
      "newer",
    );
  });

  it("does nothing without a draft or a change of name", () => {
    moveComposerDraft("kiki", "kiki.studio");
    expect(window.localStorage.length).toBe(0);
    window.localStorage.setItem(composerDraftKey("kiki"), "draft");
    moveComposerDraft("kiki", "kiki");
    expect(window.localStorage.getItem(composerDraftKey("kiki"))).toBe("draft");
  });
});
